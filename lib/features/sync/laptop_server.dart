import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';

import '../../core/constants.dart';
import '../../core/security/tls_manager.dart';
import '../../core/storage/app_database.dart';
import '../../core/storage/blob_storage.dart';
import '../delete_flow/delete_flow_service.dart';
import '../screenshots/screenshot_import_service.dart';
import 'sync_apply.dart';
import 'sync_diff.dart';

typedef ScreenshotImportHandler = Future<Response> Function(Request request);

/// Laptop-side encrypted HTTPS sync server (default `0.0.0.0:8080`) plus a
/// loopback-only HTTP listener (default `127.0.0.1:8081`) for local screenshot
/// imports (Phase 6).
class LaptopServer {
  final AppDatabase db;
  final BlobStorage blobStorage;
  final int port;
  final int loopbackPort;
  final InternetAddress bindAddress;

  /// Optional override wired in tests or custom screenshot dirs.
  ScreenshotImportHandler? importScreenshotHandler;
  final ScreenshotImportService screenshotImportService;

  HttpServer? _httpsServer;
  HttpServer? _loopbackServer;
  ServerCertificateInfo? _certInfo;

  /// Emits whenever a phone completes a manifest sync or blob upload so the
  /// desktop top bar reflects live connectivity immediately.
  final ValueNotifier<DateTime?> lastSyncAt = ValueNotifier<DateTime?>(null);

  LaptopServer({
    required this.db,
    required this.blobStorage,
    this.port = AppConstants.defaultServerPort,
    this.loopbackPort = AppConstants.defaultLoopbackPort,
    InternetAddress? bindAddress,
    ScreenshotImportService? screenshotImportService,
  })  : bindAddress = bindAddress ?? InternetAddress.anyIPv4,
        screenshotImportService = screenshotImportService ??
            ScreenshotImportService(db: db, blobStorage: blobStorage);

  bool get isRunning => _httpsServer != null;
  int? get boundPort => _httpsServer?.port;
  int? get boundLoopbackPort => _loopbackServer?.port;
  ServerCertificateInfo? get certInfo => _certInfo;

  Future<void> start({bool startLoopback = true}) async {
    if (_httpsServer != null) return;

    final certInfo = await TlsManager.ensureServerCertificate(
      blobStorage.certsDir,
    );
    _certInfo = certInfo;

    final router = Router()
      ..get('/health', _handleHealth)
      ..post('/sync/commands', _requireAuth(_handleSyncCommands))
      ..post('/sync/manifest', _requireAuth(_handleSyncManifest))
      ..put('/blobs/<hash>', _requireAuthBlob(_handlePutBlob))
      ..get('/blobs/<hash>', _requireAuthBlob(_handleGetBlob));

    final pipeline = const Pipeline()
        .addMiddleware(_errorGuardMiddleware)
        .addHandler(router.call);

    _httpsServer = await shelf_io.serve(
      pipeline,
      bindAddress,
      port,
      securityContext: certInfo.createServerSecurityContext(),
    );

    if (startLoopback) {
      final localRouter = Router()
        ..post('/local/import-screenshot', _handleImportScreenshot);
      final localPipeline = const Pipeline()
          .addMiddleware(_loopbackGuardMiddleware)
          .addMiddleware(_errorGuardMiddleware)
          .addHandler(localRouter.call);

      _loopbackServer = await shelf_io.serve(
        localPipeline,
        InternetAddress.loopbackIPv4,
        loopbackPort,
      );
    }
  }

  Future<void> stop() async {
    await _httpsServer?.close(force: true);
    _httpsServer = null;
    await _loopbackServer?.close(force: true);
    _loopbackServer = null;
  }

  // ---------------------------------------------------------------------------
  // Middleware
  // ---------------------------------------------------------------------------

  Middleware get _errorGuardMiddleware => (innerHandler) {
        return (request) async {
          try {
            return await innerHandler(request);
          } on PayloadTooLargeException {
            return _jsonResponse(413, {'error': 'payload_too_large'});
          } on FormatException {
            return _jsonResponse(400, {'error': 'invalid_json'});
          } catch (_) {
            // Never leak stack traces or internal paths to clients.
            return _jsonResponse(500, {'error': 'internal_server_error'});
          }
        };
      };

  /// Blocks browser CSRF and DNS rebinding against the loopback-only listener.
  Middleware get _loopbackGuardMiddleware => (innerHandler) {
        return (request) async {
          if (request.headers['origin'] != null) {
            return _jsonResponse(403, {'error': 'browser_origin_rejected'});
          }
          final host = (request.headers['host'] ?? '').toLowerCase();
          final hostOnly = host.split(':').first;
          if (hostOnly != '127.0.0.1' && hostOnly != 'localhost') {
            return _jsonResponse(403, {'error': 'invalid_host_header'});
          }
          return innerHandler(request);
        };
      };

  Handler _requireAuth(Handler inner) {
    return (request) async {
      if (!await _isAuthorized(request)) {
        return _jsonResponse(401, {'error': 'unauthorized'});
      }
      return inner(request);
    };
  }

  Future<Response> Function(Request, String) _requireAuthBlob(
    Future<Response> Function(Request, String) inner,
  ) {
    return (request, hash) async {
      if (!await _isAuthorized(request)) {
        return _jsonResponse(401, {'error': 'unauthorized'});
      }
      if (!AppConstants.sha256HexPattern.hasMatch(hash)) {
        return _jsonResponse(400, {'error': 'invalid_blob_hash'});
      }
      return inner(request, hash);
    };
  }

  Future<bool> _isAuthorized(Request request) async {
    final header = request.headers['authorization'];
    if (header == null || !header.startsWith('Bearer ')) return false;
    final token = header.substring(7).trim();
    if (token.isEmpty) return false;

    final peers = await db.select(db.peerConfig).get();
    var matched = false;
    for (final peer in peers) {
      if (peer.sharedToken.isNotEmpty &&
          TlsManager.constantTimeEquals(token, peer.sharedToken)) {
        matched = true;
      }
    }
    return matched;
  }

  // ---------------------------------------------------------------------------
  // Step 0: Health
  // ---------------------------------------------------------------------------

  Future<Response> _handleHealth(Request request) async {
    final deviceId = await db.vaultDao.getDeviceId();
    final syncEnabled = await db.vaultDao.isSyncEnabled();
    return _jsonResponse(
      syncEnabled ? 200 : 503,
      {
        'device_id': deviceId,
        'sync_enabled': syncEnabled,
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Step 1: Command Queue (MUST RUN FIRST, idempotent)
  // ---------------------------------------------------------------------------

  Future<Response> _handleSyncCommands(Request request) async {
    if (!await db.vaultDao.isSyncEnabled()) {
      return _jsonResponse(503, {'error': 'sync_paused'});
    }

    final body = await readBoundedJsonMap(request);
    final rawCommands = (body['commands'] as List<dynamic>?) ?? const [];
    final incomingAckedIds = ((body['acked_cmd_ids'] as List<dynamic>?) ?? const [])
        .whereType<String>()
        .toList();

    final deleteService = DeleteFlowService(db: db);

    // Mark laptop's own previously sent commands as acked if phone confirmed them.
    if (incomingAckedIds.isNotEmpty) {
      await deleteService.markCommandsAcked(incomingAckedIds);
    }

    final ackedForPhone = <String>[];
    for (final entry in rawCommands) {
      if (entry is! Map<String, dynamic>) continue;
      final cmdId = entry['cmd_id'];
      final action = entry['action'];
      final itemId = entry['item_id'];
      if (cmdId is! String || action is! String || itemId is! String) continue;
      if (!CommandAction.all.contains(action)) continue;

      // Idempotent apply: re-receiving a command is a safe no-op that still
      // returns its cmd_id in acked_cmd_ids in case a prior response dropped.
      await applyIncomingCommand(
        db: db,
        action: action,
        itemId: itemId,
        localDeviceRole: DeviceRole.laptop,
      );
      ackedForPhone.add(cmdId);
    }

    final pendingForPhone =
        await deleteService.getPendingCommandsFor(DeviceRole.phone);

    return _jsonResponse(200, {
      'acked_cmd_ids': ackedForPhone,
      'pending_commands': [
        for (final cmd in pendingForPhone)
          {
            'cmd_id': cmd.cmdId,
            'action': cmd.action,
            'item_id': cmd.itemId,
            'target_device': cmd.targetDevice,
            'created_at': cmd.createdAt,
          },
      ],
    });
  }

  // ---------------------------------------------------------------------------
  // Step 2: Manifest Diff
  // ---------------------------------------------------------------------------

  Future<Response> _handleSyncManifest(Request request) async {
    if (!await db.vaultDao.isSyncEnabled()) {
      return _jsonResponse(503, {'error': 'sync_paused'});
    }

    final body = await readBoundedJsonMap(request);
    final rawDeviceName = body['device_name'];
    if (rawDeviceName is String) {
      final cleanName = rawDeviceName
          .replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '')
          .trim();
      if (cleanName.isNotEmpty) {
        final capped = cleanName.length > 80
            ? cleanName.substring(0, 80)
            : cleanName;
        final authHeader = request.headers['authorization'];
        final token = (authHeader != null && authHeader.startsWith('Bearer '))
            ? authHeader.substring(7).trim()
            : '';
        final peers = await db.select(db.peerConfig).get();
        for (final peer in peers) {
          if (token.isNotEmpty &&
              peer.sharedToken.isNotEmpty &&
              TlsManager.constantTimeEquals(token, peer.sharedToken) &&
              peer.peerName != capped) {
            await (db.update(db.peerConfig)
                  ..where((t) => t.peerDeviceId.equals(peer.peerDeviceId)))
                .write(PeerConfigCompanion(peerName: Value(capped)));
          }
        }
      }
    }
    final rawItems = (body['items'] as List<dynamic>?) ?? const [];
    final phoneItems = <SyncItemDto>[];
    for (final entry in rawItems) {
      if (entry is Map<String, dynamic>) {
        phoneItems.add(SyncItemDto.fromJson(entry));
      }
    }

    final laptopRows = await db.vaultDao.getAllItems(includeDeleted: true);
    final laptopItems = laptopRows.map(SyncItemDto.fromVaultItem).toList();

    final diff = computeSyncDiff(
      phoneItems: phoneItems,
      laptopItems: laptopItems,
    );

    final neededBlobs = <String>{};
    final downloadBlobs = <String>{};

    await db.transaction(() async {
      // Apply Phone -> Laptop updates in parent-before-child order.
      for (final item in diff.toUpload) {
        final hash = item.blobHash;
        final needsBlob =
            hash != null && hash.isNotEmpty && !await blobStorage.blobExists(hash);
        if (needsBlob) neededBlobs.add(hash);

        await upsertSyncedItem(
          db,
          item,
          // Keep baseline behind until missing blob is verified in Step 3.
          lastSyncedVersion: needsBlob ? 0 : item.version,
        );
      }

      // Apply Conflict Copies on Laptop too (preserving Phone's content).
      for (final conflict in diff.conflictCopies) {
        final hash = conflict.blobHash;
        final needsBlob =
            hash != null && hash.isNotEmpty && !await blobStorage.blobExists(hash);
        if (needsBlob) neededBlobs.add(hash);
        if (hash != null && hash.isNotEmpty) downloadBlobs.add(hash);

        await upsertSyncedItem(
          db,
          conflict,
          lastSyncedVersion: needsBlob ? 0 : conflict.version,
        );
      }

      // Record download blobs & mark already-converged items synced.
      for (final item in diff.toDownload) {
        final hash = item.blobHash;
        if (hash != null && hash.isNotEmpty) {
          downloadBlobs.add(hash);
        }
        await commitItemSyncedVersion(db, item.id, item.version);
      }
      for (final item in diff.converged) {
        await commitItemSyncedVersion(db, item.id, item.version);
      }
    });

    lastSyncAt.value = DateTime.now();

    return _jsonResponse(200, {
      'to_download': [for (final i in diff.toDownload) i.toJson()],
      'conflict_copies': [for (final i in diff.conflictCopies) i.toJson()],
      'converged_ids': [for (final i in diff.converged) i.id],
      'needed_blobs': neededBlobs.toList(),
      'download_blobs': downloadBlobs.toList(),
    });
  }

  // ---------------------------------------------------------------------------
  // Step 3: Content-Addressed Blobs
  // ---------------------------------------------------------------------------

  Future<Response> _handlePutBlob(Request request, String hash) async {
    if (!await db.vaultDao.isSyncEnabled()) {
      return _jsonResponse(503, {'error': 'sync_paused'});
    }

    final partFile = blobStorage.createStagingFile();
    final sink = partFile.openWrite();
    var received = 0;
    var sinkClosed = false;

    try {
      await for (final chunk in request.read()) {
        received += chunk.length;
        if (received > AppConstants.maxBlobSizeBytes) {
          throw BlobTooLargeException(
            maxBytes: AppConstants.maxBlobSizeBytes,
            receivedBytes: received,
          );
        }
        sink.add(chunk);
      }
      await sink.flush();
      await sink.close();
      sinkClosed = true;

      final result = await blobStorage.verifyAndPromotePart(partFile, hash);

      // Commit last_synced_version for any item awaiting this verified blob.
      final matching = await (db.select(db.items)
            ..where((t) => t.blobHash.equals(hash) & t.isDeleted.equals(0)))
          .get();
      for (final item in matching) {
        if (item.lastSyncedVersion < item.version) {
          await commitItemSyncedVersion(db, item.id, item.version);
        }
      }

      lastSyncAt.value = DateTime.now();

      return _jsonResponse(200, {
        'hash': result.hash,
        'size_bytes': result.sizeBytes,
      });
    } on BlobHashMismatchException {
      if (!sinkClosed) {
        try {
          await sink.close();
        } catch (_) {}
      }
      return _jsonResponse(400, {'error': 'blob_hash_mismatch'});
    } on BlobTooLargeException {
      if (!sinkClosed) {
        try {
          await sink.close();
        } catch (_) {}
      }
      if (await partFile.exists()) {
        try {
          await partFile.delete();
        } catch (_) {}
      }
      return _jsonResponse(413, {'error': 'blob_too_large'});
    } catch (_) {
      if (!sinkClosed) {
        try {
          await sink.close();
        } catch (_) {}
      }
      if (await partFile.exists()) {
        try {
          await partFile.delete();
        } catch (_) {}
      }
      rethrow;
    }
  }

  Future<Response> _handleGetBlob(Request request, String hash) async {
    if (!await db.vaultDao.isSyncEnabled()) {
      return _jsonResponse(503, {'error': 'sync_paused'});
    }

    if (!await blobStorage.blobExists(hash)) {
      return _jsonResponse(404, {'error': 'blob_not_found'});
    }
    final file = blobStorage.getBlobFile(hash);
    final stat = await file.stat();
    return Response.ok(
      file.openRead(),
      headers: {
        'content-type': 'application/octet-stream',
        'content-length': '${stat.size}',
        'x-localvault-sha256': hash,
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Phase 6 Loopback Screenshot Importer (127.0.0.1:8081 only)
  // ---------------------------------------------------------------------------

  Future<Response> _handleImportScreenshot(Request request) async {
    if (importScreenshotHandler != null) {
      return importScreenshotHandler!(request);
    }

    final body = await readBoundedJsonMap(request, maxBytes: 64 * 1024);
    final rawPath = body['path'];
    if (rawPath is! String || rawPath.trim().isEmpty) {
      return _jsonResponse(400, {'error': 'missing_screenshot_path'});
    }

    try {
      final item = await screenshotImportService.importScreenshotToVault(
        rawPath,
        deleteSourceAfterImport: true,
      );
      return _jsonResponse(200, {
        'id': item.id,
        'name': item.name,
        'parent_id': item.parentId,
        'blob_hash': item.blobHash,
        'sync_scope': item.syncScope,
      });
    } on ScreenshotSecurityException catch (e) {
      return _jsonResponse(403, {'error': e.message});
    } on InvalidScreenshotException catch (e) {
      return _jsonResponse(400, {'error': e.message});
    }
  }

  static Response _jsonResponse(int statusCode, Map<String, dynamic> body) {
    return Response(
      statusCode,
      body: jsonEncode(body),
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
  }
}
