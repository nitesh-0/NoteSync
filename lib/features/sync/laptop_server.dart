import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';

import '../../core/constants.dart';
import '../../core/security/tls_manager.dart';
import '../../core/storage/app_database.dart';
import '../../core/storage/blob_storage.dart';

typedef ScreenshotImportHandler = Future<Response> Function(Request request);

/// Laptop-side encrypted HTTPS sync server (default `0.0.0.0:8080`) plus a
/// loopback-only HTTP listener (default `127.0.0.1:8081`) for local screenshot
/// imports (wired fully in Phase 6).
class LaptopServer {
  final AppDatabase db;
  final BlobStorage blobStorage;
  final int port;
  final int loopbackPort;
  final InternetAddress bindAddress;

  /// Optional overrides wired in Phase 5 / Phase 6.
  Handler? syncCommandsHandler;
  Handler? syncManifestHandler;
  Future<Response> Function(Request request, String hash)? putBlobHandler;
  Future<Response> Function(Request request, String hash)? getBlobHandler;
  ScreenshotImportHandler? importScreenshotHandler;

  HttpServer? _httpsServer;
  HttpServer? _loopbackServer;
  ServerCertificateInfo? _certInfo;

  LaptopServer({
    required this.db,
    required this.blobStorage,
    this.port = AppConstants.defaultServerPort,
    this.loopbackPort = AppConstants.defaultLoopbackPort,
    InternetAddress? bindAddress,
  }) : bindAddress = bindAddress ?? InternetAddress.anyIPv4;

  bool get isRunning => _httpsServer != null;
  int? get boundPort => _httpsServer?.port;
  int? get boundLoopbackPort => _loopbackServer?.port;
  ServerCertificateInfo? get certInfo => _certInfo;

  /// Starts the TLS HTTPS server and optional loopback HTTP server.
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
          } catch (_) {
            // Never leak stack traces or internal filesystem paths to clients.
            return _jsonResponse(
              500,
              {'error': 'internal_server_error'},
            );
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
      final authorized = await _isAuthorized(request);
      if (!authorized) {
        return _jsonResponse(401, {'error': 'unauthorized'});
      }
      return inner(request);
    };
  }

  Future<Response> Function(Request, String) _requireAuthBlob(
    Future<Response> Function(Request, String) inner,
  ) {
    return (request, hash) async {
      final authorized = await _isAuthorized(request);
      if (!authorized) {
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
  // Endpoints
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

  Future<Response> _handleSyncCommands(Request request) async {
    if (syncCommandsHandler != null) {
      return syncCommandsHandler!(request);
    }
    return _jsonResponse(
      501,
      {'error': 'sync_commands_not_implemented_yet', 'phase': 5},
    );
  }

  Future<Response> _handleSyncManifest(Request request) async {
    if (syncManifestHandler != null) {
      return syncManifestHandler!(request);
    }
    return _jsonResponse(
      501,
      {'error': 'sync_manifest_not_implemented_yet', 'phase': 5},
    );
  }

  Future<Response> _handlePutBlob(Request request, String hash) async {
    if (putBlobHandler != null) {
      return putBlobHandler!(request, hash);
    }
    return _jsonResponse(
      501,
      {'error': 'blob_upload_not_implemented_yet', 'phase': 5},
    );
  }

  Future<Response> _handleGetBlob(Request request, String hash) async {
    if (getBlobHandler != null) {
      return getBlobHandler!(request, hash);
    }
    return _jsonResponse(
      501,
      {'error': 'blob_download_not_implemented_yet', 'phase': 5},
    );
  }

  Future<Response> _handleImportScreenshot(Request request) async {
    if (importScreenshotHandler != null) {
      return importScreenshotHandler!(request);
    }
    return _jsonResponse(
      501,
      {'error': 'import_screenshot_not_implemented_yet', 'phase': 6},
    );
  }

  static Response _jsonResponse(int statusCode, Map<String, dynamic> body) {
    return Response(
      statusCode,
      body: jsonEncode(body),
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
  }
}
