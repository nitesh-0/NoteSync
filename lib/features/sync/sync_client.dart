import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/services.dart';

import '../../core/constants.dart';
import '../../core/security/tls_manager.dart';
import '../../core/storage/app_database.dart';
import '../../core/storage/blob_storage.dart';
import '../delete_flow/delete_flow_service.dart';
import 'mdns_service.dart';
import 'sync_apply.dart';
import 'sync_diff.dart';

enum SyncOutcome {
  synced,
  paused,
  offline,
  unpaired,
  authFailed,
  alreadyRunning,
  error,
}

class SyncResult {
  final SyncOutcome outcome;
  final String message;
  final int uploadedBlobs;
  final int downloadedBlobs;
  final int appliedCommands;
  final int conflictCopiesCreated;

  const SyncResult({
    required this.outcome,
    required this.message,
    this.uploadedBlobs = 0,
    this.downloadedBlobs = 0,
    this.appliedCommands = 0,
    this.conflictCopiesCreated = 0,
  });

  bool get ok => outcome == SyncOutcome.synced;
}

/// Phone-side Pure HTTP sync orchestrator executing strictly in order:
///   Step 0: `GET /health`
///   Step 1: `POST /sync/commands` (MUST run first, idempotent)
///   Step 2: `POST /sync/manifest` (diff & conflict copies)
///   Step 3: `PUT`/`GET /blobs/<hash>` (streaming + SHA-256 verification)
///
/// Guarded by a single-flight lock so overlapping triggers never collide.
class SyncClient {
  final AppDatabase db;
  final BlobStorage blobStorage;
  final MdnsService mdnsService;
  final Duration requestTimeout;

  static const MethodChannel _deviceChannel =
      MethodChannel('com.localvault/multicast');
  String? _cachedDeviceName;

  bool _syncInFlight = false;

  Future<String> _resolveLocalDeviceName() async {
    if (_cachedDeviceName != null) return _cachedDeviceName!;
    if (Platform.isAndroid) {
      try {
        final name = await _deviceChannel.invokeMethod<String>('getDeviceName');
        if (name != null && name.trim().isNotEmpty) {
          _cachedDeviceName = name.trim();
          return _cachedDeviceName!;
        }
      } catch (_) {}
    }
    final host = Platform.localHostname.trim();
    _cachedDeviceName = host.isNotEmpty
        ? host
        : (Platform.isAndroid ? 'Android Phone' : 'LocalVault Device');
    return _cachedDeviceName!;
  }

  SyncClient({
    required this.db,
    required this.blobStorage,
    MdnsService? mdnsService,
    this.requestTimeout = const Duration(seconds: 12),
  }) : mdnsService = mdnsService ?? MdnsService();

  bool get isSyncing => _syncInFlight;

  Future<SyncResult> syncNow({
    Uri? targetUriOverride,
    bool skipMdns = false,
  }) async {
    if (_syncInFlight) {
      return const SyncResult(
        outcome: SyncOutcome.alreadyRunning,
        message: 'Sync already in progress.',
      );
    }

    _syncInFlight = true;
    HttpClient? client;
    try {
      if (!await db.vaultDao.isSyncEnabled()) {
        return const SyncResult(
          outcome: SyncOutcome.paused,
          message: 'Sync is paused on this device.',
        );
      }

      final peers = await db.select(db.peerConfig).get();
      if (peers.isEmpty) {
        return const SyncResult(
          outcome: SyncOutcome.unpaired,
          message: 'No laptop paired yet. Open Settings to pair.',
        );
      }
      final peer = peers.first;

      final baseUri = targetUriOverride ??
          await mdnsService.resolvePeerUri(
            peer: peer,
            dao: db.vaultDao,
            skipMdns: skipMdns,
          );
      if (baseUri == null) {
        return const SyncResult(
          outcome: SyncOutcome.offline,
          message: 'Laptop not found on local network.',
        );
      }

      client = TlsManager.createPinnedHttpClient(
        peer.certFingerprint,
        connectionTimeout: requestTimeout,
      );

      // -----------------------------------------------------------------------
      // Step 0: Health check
      // -----------------------------------------------------------------------
      final healthRes = await _getJson(client, baseUri.replace(path: '/health'));
      if (healthRes.statusCode == 503) {
        return const SyncResult(
          outcome: SyncOutcome.paused,
          message: 'Laptop sync is paused',
        );
      }
      if (healthRes.statusCode != 200) {
        return SyncResult(
          outcome: SyncOutcome.offline,
          message: 'Laptop health check failed (HTTP ${healthRes.statusCode}).',
        );
      }

      // -----------------------------------------------------------------------
      // Step 1: Command Queue (MUST RUN FIRST)
      // -----------------------------------------------------------------------
      final deleteService = DeleteFlowService(db: db);
      final pendingOutgoing =
          await deleteService.getPendingCommandsFor(DeviceRole.laptop);

      final cmdRes = await _postJson(
        client,
        baseUri.replace(path: '/sync/commands'),
        token: peer.sharedToken,
        body: {
          'commands': [
            for (final cmd in pendingOutgoing)
              {
                'cmd_id': cmd.cmdId,
                'action': cmd.action,
                'item_id': cmd.itemId,
                'target_device': cmd.targetDevice,
                'created_at': cmd.createdAt,
              },
          ],
          'acked_cmd_ids': const <String>[],
        },
      );

      if (cmdRes.statusCode == 401) {
        return const SyncResult(
          outcome: SyncOutcome.authFailed,
          message: 'Authentication failed. Re-pair with your laptop.',
        );
      }
      if (cmdRes.statusCode == 503) {
        return const SyncResult(
          outcome: SyncOutcome.paused,
          message: 'Laptop sync is paused',
        );
      }
      if (cmdRes.statusCode != 200) {
        return SyncResult(
          outcome: SyncOutcome.error,
          message: 'Command sync failed (HTTP ${cmdRes.statusCode}).',
        );
      }

      final ackedByLaptop =
          ((cmdRes.json['acked_cmd_ids'] as List<dynamic>?) ?? const [])
              .whereType<String>()
              .toList();
      if (ackedByLaptop.isNotEmpty) {
        await deleteService.markCommandsAcked(ackedByLaptop);
      }

      final incomingCommands =
          (cmdRes.json['pending_commands'] as List<dynamic>?) ?? const [];
      final acksToSend = <String>[];
      var appliedCount = 0;

      for (final raw in incomingCommands) {
        if (raw is! Map<String, dynamic>) continue;
        final cmdId = raw['cmd_id'];
        final action = raw['action'];
        final itemId = raw['item_id'];
        if (cmdId is! String || action is! String || itemId is! String) continue;
        if (!CommandAction.all.contains(action)) continue;

        await applyIncomingCommand(
          db: db,
          action: action,
          itemId: itemId,
          localDeviceRole: DeviceRole.phone,
        );
        acksToSend.add(cmdId);
        appliedCount++;
      }

      // Immediately ACK laptop's applied commands so both queues converge cleanly.
      if (acksToSend.isNotEmpty) {
        await _postJson(
          client,
          baseUri.replace(path: '/sync/commands'),
          token: peer.sharedToken,
          body: {
            'commands': const <Map<String, dynamic>>[],
            'acked_cmd_ids': acksToSend,
          },
        );
      }

      // -----------------------------------------------------------------------
      // Step 2: Manifest Diff
      // -----------------------------------------------------------------------
      final phoneRows = await db.vaultDao.getAllItems(includeDeleted: true);
      final phoneDtos = phoneRows.map(SyncItemDto.fromVaultItem).toList();
      final localDeviceName = await _resolveLocalDeviceName();

      final manifestRes = await _postJson(
        client,
        baseUri.replace(path: '/sync/manifest'),
        token: peer.sharedToken,
        body: {
          'device_name': localDeviceName,
          'items': [for (final item in phoneDtos) item.toJson()],
        },
      );

      if (manifestRes.statusCode == 401) {
        return const SyncResult(
          outcome: SyncOutcome.authFailed,
          message: 'Authentication failed during manifest sync.',
        );
      }
      if (manifestRes.statusCode == 503) {
        return const SyncResult(
          outcome: SyncOutcome.paused,
          message: 'Laptop sync is paused',
        );
      }
      if (manifestRes.statusCode != 200) {
        return SyncResult(
          outcome: SyncOutcome.error,
          message: 'Manifest sync failed (HTTP ${manifestRes.statusCode}).',
        );
      }

      final toDownload =
          ((manifestRes.json['to_download'] as List<dynamic>?) ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(SyncItemDto.fromJson)
              .toList();
      final conflictCopies =
          ((manifestRes.json['conflict_copies'] as List<dynamic>?) ?? const [])
              .whereType<Map<String, dynamic>>()
              .map(SyncItemDto.fromJson)
              .toList();
      final convergedIds =
          ((manifestRes.json['converged_ids'] as List<dynamic>?) ?? const [])
              .whereType<String>()
              .toSet();
      final neededBlobs =
          ((manifestRes.json['needed_blobs'] as List<dynamic>?) ?? const [])
              .whereType<String>()
              .toSet();
      final downloadBlobs =
          ((manifestRes.json['download_blobs'] as List<dynamic>?) ?? const [])
              .whereType<String>()
              .toSet();

      // -----------------------------------------------------------------------
      // Step 3: Blob Transfers (upload missing on laptop, download missing here)
      // -----------------------------------------------------------------------
      var uploadedBlobs = 0;
      for (final hash in neededBlobs) {
        if (!AppConstants.sha256HexPattern.hasMatch(hash)) continue;
        if (!await blobStorage.blobExists(hash)) continue;
        final status = await _putBlob(
          client,
          baseUri.replace(path: '/blobs/$hash'),
          token: peer.sharedToken,
          hash: hash,
        );
        if (status != 200) {
          return SyncResult(
            outcome: SyncOutcome.error,
            message: 'Blob upload failed for ${hash.substring(0, 8)} (HTTP $status).',
          );
        }
        uploadedBlobs++;
      }

      var downloadedBlobs = 0;
      for (final hash in downloadBlobs) {
        if (!AppConstants.sha256HexPattern.hasMatch(hash)) continue;
        if (await blobStorage.blobExists(hash)) continue;
        await _getBlobAndVerify(
          client,
          baseUri.replace(path: '/blobs/$hash'),
          token: peer.sharedToken,
          expectedHash: hash,
        );
        downloadedBlobs++;
      }

      // Commit metadata & last_synced_version ONLY AFTER all blobs verified!
      await db.transaction(() async {
        for (final item in sortParentBeforeChild(toDownload)) {
          await upsertSyncedItem(
            db,
            item,
            lastSyncedVersion: item.version,
          );
        }
        for (final conflict in sortParentBeforeChild(conflictCopies)) {
          await upsertSyncedItem(
            db,
            conflict,
            lastSyncedVersion: conflict.version,
          );
        }
        // Mark uploaded / converged phone items as synced.
        final downloadIds = {
          ...toDownload.map((e) => e.id),
          ...conflictCopies.map((e) => e.id),
        };
        for (final local in phoneDtos) {
          if (local.syncScope == SyncScope.both &&
              local.isDeleted == 0 &&
              !downloadIds.contains(local.id)) {
            if (convergedIds.contains(local.id) ||
                local.version > local.lastSyncedVersion) {
              await commitItemSyncedVersion(db, local.id, local.version);
            }
          }
        }
        await (db.update(db.peerConfig)
              ..where((t) => t.peerDeviceId.equals(peer.peerDeviceId)))
            .write(
          PeerConfigCompanion(
            lastKnownIp: Value(baseUri.host),
            lastSyncAt: Value(DateTime.now().millisecondsSinceEpoch),
          ),
        );
      });

      return SyncResult(
        outcome: SyncOutcome.synced,
        message:
            'Synced ($uploadedBlobs uploaded, $downloadedBlobs downloaded'
            '${conflictCopies.isNotEmpty ? ', ${conflictCopies.length} conflict copy' : ''}).',
        uploadedBlobs: uploadedBlobs,
        downloadedBlobs: downloadedBlobs,
        appliedCommands: appliedCount,
        conflictCopiesCreated: conflictCopies.length,
      );
    } on HandshakeException catch (e) {
      return SyncResult(
        outcome: SyncOutcome.error,
        message: 'TLS pin verification failed: ${e.message}',
      );
    } on SocketException catch (e) {
      return SyncResult(
        outcome: SyncOutcome.offline,
        message: 'Laptop unreachable (${e.message}).',
      );
    } on BlobHashMismatchException {
      return const SyncResult(
        outcome: SyncOutcome.error,
        message: 'Downloaded blob failed SHA-256 verification and was discarded.',
      );
    } catch (e) {
      return SyncResult(
        outcome: SyncOutcome.error,
        message: 'Sync error: $e',
      );
    } finally {
      client?.close(force: true);
      _syncInFlight = false;
    }
  }

  Future<({int statusCode, Map<String, dynamic> json})> _getJson(
    HttpClient client,
    Uri uri,
  ) async {
    final req = await client.getUrl(uri).timeout(requestTimeout);
    final res = await req.close().timeout(requestTimeout);
    final text = await utf8.decodeStream(res).timeout(requestTimeout);
    Map<String, dynamic> parsed = const {};
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic>) parsed = decoded;
    } catch (_) {}
    return (statusCode: res.statusCode, json: parsed);
  }

  Future<({int statusCode, Map<String, dynamic> json})> _postJson(
    HttpClient client,
    Uri uri, {
    required String token,
    required Map<String, dynamic> body,
  }) async {
    final req = await client.postUrl(uri).timeout(requestTimeout);
    req.headers.set('Authorization', 'Bearer $token');
    req.headers.contentType = ContentType.json;
    final payload = utf8.encode(jsonEncode(body));
    req.contentLength = payload.length;
    req.add(payload);
    final res = await req.close().timeout(requestTimeout);
    final text = await utf8.decodeStream(res).timeout(requestTimeout);
    Map<String, dynamic> parsed = const {};
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic>) parsed = decoded;
    } catch (_) {}
    return (statusCode: res.statusCode, json: parsed);
  }

  Future<int> _putBlob(
    HttpClient client,
    Uri uri, {
    required String token,
    required String hash,
  }) async {
    final file = blobStorage.getBlobFile(hash);
    final stat = await file.stat();
    final req = await client.putUrl(uri).timeout(requestTimeout);
    req.headers.set('Authorization', 'Bearer $token');
    req.headers.contentType = ContentType.binary;
    req.contentLength = stat.size;
    await req.addStream(file.openRead());
    final res = await req.close().timeout(requestTimeout);
    await res.drain<void>();
    return res.statusCode;
  }

  Future<void> _getBlobAndVerify(
    HttpClient client,
    Uri uri, {
    required String token,
    required String expectedHash,
  }) async {
    final req = await client.getUrl(uri).timeout(requestTimeout);
    req.headers.set('Authorization', 'Bearer $token');
    final res = await req.close().timeout(requestTimeout);
    if (res.statusCode != 200) {
      await res.drain<void>();
      throw HttpException(
        'Failed to download blob $expectedHash (HTTP ${res.statusCode}).',
      );
    }

    final partFile = blobStorage.createStagingFile();
    final sink = partFile.openWrite();
    var sinkClosed = false;
    try {
      await for (final chunk in res) {
        sink.add(chunk);
      }
      await sink.flush();
      await sink.close();
      sinkClosed = true;
      await blobStorage.verifyAndPromotePart(partFile, expectedHash);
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
}
