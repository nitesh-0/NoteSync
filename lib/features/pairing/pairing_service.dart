import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';

import '../../core/constants.dart';
import '../../core/security/tls_manager.dart';
import '../../core/storage/app_database.dart';
import '../../core/storage/blob_storage.dart';
import 'pairing_models.dart';

class HealthProbeResult {
  final bool reachable;
  final bool syncEnabled;
  final int? statusCode;
  final String? deviceId;
  final String? error;

  const HealthProbeResult({
    required this.reachable,
    required this.syncEnabled,
    this.statusCode,
    this.deviceId,
    this.error,
  });
}

class PairingService {
  static const String laptopPhoneSlotPeerId = 'paired-phone';

  final AppDatabase db;
  final BlobStorage blobStorage;

  PairingService({
    required this.db,
    required this.blobStorage,
  });

  /// Ensures the laptop certificate and a 256-bit shared token exist, persists
  /// the token inside `peer_config` so `LaptopServer` accepts it immediately,
  /// and returns the QR payload.
  Future<PairingPayload> getOrCreateLaptopPairingPayload({
    required String ip,
    int port = AppConstants.defaultServerPort,
    bool forceRegenerateToken = false,
  }) async {
    final certInfo = await TlsManager.ensureServerCertificate(
      blobStorage.certsDir,
    );
    final deviceId = await db.vaultDao.getDeviceId();
    final existingPeers = await db.select(db.peerConfig).get();

    String token;
    if (!forceRegenerateToken && existingPeers.isNotEmpty) {
      token = existingPeers.first.sharedToken;
    } else {
      token = TlsManager.generateSharedToken();
      await db.into(db.peerConfig).insertOnConflictUpdate(
            PeerConfigCompanion.insert(
              peerDeviceId: existingPeers.isNotEmpty
                  ? existingPeers.first.peerDeviceId
                  : laptopPhoneSlotPeerId,
              peerName: 'Paired Phone',
              sharedToken: token,
              certFingerprint: certInfo.fingerprintSha256,
              port: Value(port),
            ),
          );
    }

    final hostname = Platform.localHostname.isNotEmpty
        ? Platform.localHostname
        : 'LocalVault Laptop';

    return PairingPayload(
      deviceId: deviceId,
      name: hostname,
      token: token,
      certFingerprint: certInfo.fingerprintSha256,
      ip: ip,
      port: port,
    );
  }

  /// Saves the scanned/pasted laptop pairing config on Android and immediately
  /// verifies the pinned TLS handshake against `GET /health`.
  Future<HealthProbeResult> pairAndVerifyLaptop(PairingPayload payload) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    await db.into(db.peerConfig).insertOnConflictUpdate(
          PeerConfigCompanion.insert(
            peerDeviceId: payload.deviceId,
            peerName: payload.name,
            sharedToken: payload.token,
            certFingerprint: payload.certFingerprint.toLowerCase(),
            lastKnownIp: Value(payload.ip),
            port: Value(payload.port),
            lastSyncAt: Value(now),
          ),
        );

    return probeHealthPinned(
      host: payload.ip,
      port: payload.port,
      expectedFingerprint: payload.certFingerprint,
    );
  }

  /// Calls `GET https://<host>:<port>/health` using strict SHA-256 certificate
  /// fingerprint pinning.
  static Future<HealthProbeResult> probeHealthPinned({
    required String host,
    required int port,
    required String expectedFingerprint,
    Duration timeout = const Duration(seconds: 6),
  }) async {
    HttpClient? client;
    try {
      client = TlsManager.createPinnedHttpClient(
        expectedFingerprint,
        connectionTimeout: timeout,
      );
      final uri = Uri(scheme: 'https', host: host, port: port, path: '/health');
      final request = await client.getUrl(uri).timeout(timeout);
      final response = await request.close().timeout(timeout);
      final body = await utf8.decodeStream(response);

      String? deviceId;
      var syncEnabled = response.statusCode == 200;
      try {
        final decoded = jsonDecode(body);
        if (decoded is Map<String, dynamic>) {
          deviceId = decoded['device_id'] as String?;
          if (decoded['sync_enabled'] is bool) {
            syncEnabled = decoded['sync_enabled'] as bool;
          }
        }
      } catch (_) {}

      return HealthProbeResult(
        reachable: response.statusCode == 200 || response.statusCode == 503,
        syncEnabled: syncEnabled,
        statusCode: response.statusCode,
        deviceId: deviceId,
        error: response.statusCode == 503
            ? 'Connected via pinned TLS, but laptop sync is currently paused.'
            : (response.statusCode == 200
                ? null
                : 'Unexpected HTTP ${response.statusCode}'),
      );
    } on HandshakeException catch (e) {
      return HealthProbeResult(
        reachable: false,
        syncEnabled: false,
        error: 'TLS certificate pin mismatch or handshake failed: ${e.message}',
      );
    } on SocketException catch (e) {
      return HealthProbeResult(
        reachable: false,
        syncEnabled: false,
        error: 'Could not reach laptop at $host:$port (${e.message}).',
      );
    } catch (e) {
      return HealthProbeResult(
        reachable: false,
        syncEnabled: false,
        error: 'Health check failed: $e',
      );
    } finally {
      client?.close(force: true);
    }
  }
}
