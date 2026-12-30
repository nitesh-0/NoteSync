import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localvault/core/constants.dart';
import 'package:localvault/core/security/tls_manager.dart';
import 'package:localvault/core/storage/app_database.dart';
import 'package:localvault/core/storage/blob_storage.dart';
import 'package:localvault/features/pairing/pairing_models.dart';
import 'package:localvault/features/pairing/pairing_providers.dart';
import 'package:localvault/features/pairing/pairing_service.dart';
import 'package:localvault/features/pairing/widgets/pairing_settings_modal.dart';
import 'package:localvault/features/sync/laptop_server.dart';
import 'package:localvault/features/vault/theme/notion_theme.dart';
import 'package:localvault/features/vault/vault_providers.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('TlsManager', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('lv_tls_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('generateSharedToken produces unique 256-bit hex tokens', () {
      final t1 = TlsManager.generateSharedToken();
      final t2 = TlsManager.generateSharedToken();
      expect(t1.length, 64);
      expect(t2.length, 64);
      expect(t1, isNot(equals(t2)));
      expect(AppConstants.sha256HexPattern.hasMatch(t1), isTrue);
    });

    test('constantTimeEquals matches accurately', () {
      expect(TlsManager.constantTimeEquals('abcdef', 'abcdef'), isTrue);
      expect(TlsManager.constantTimeEquals('abcdef', 'abcdeg'), isFalse);
      expect(TlsManager.constantTimeEquals('short', 'longer'), isFalse);
    });

    test('generates self-signed cert + key with strict perms and idempotent reload',
        () async {
      final info1 = await TlsManager.ensureServerCertificate(tempDir);
      expect(await info1.certFile.exists(), isTrue);
      expect(await info1.keyFile.exists(), isTrue);
      expect(
        AppConstants.sha256HexPattern.hasMatch(info1.fingerprintSha256),
        isTrue,
      );

      if (Platform.isLinux) {
        final stat = await info1.keyFile.stat();
        final perms = stat.mode & 0x1ff;
        expect(perms, 0x180); // 0600
      }

      final info2 = await TlsManager.ensureServerCertificate(tempDir);
      expect(info2.fingerprintSha256, info1.fingerprintSha256);
    });

    test('createPinnedHttpClient rejects malformed fingerprints', () {
      expect(
        () => TlsManager.createPinnedHttpClient('not-a-valid-sha256'),
        throwsA(isA<TlsCertificateException>()),
      );
    });
  });

  group('PairingPayload & LAN IP filtering', () {
    test('round-trips valid payload and rejects malformed payloads', () {
      final token = TlsManager.generateSharedToken();
      final fp = 'a' * 64;
      final payload = PairingPayload(
        deviceId: 'dev-123',
        name: 'My Laptop',
        token: token,
        certFingerprint: fp,
        ip: '192.168.1.42',
        port: 8080,
      );

      final parsed = PairingPayload.parseJsonString(payload.toJsonString());
      expect(parsed.deviceId, 'dev-123');
      expect(parsed.name, 'My Laptop');
      expect(parsed.token, token);
      expect(parsed.certFingerprint, fp);
      expect(parsed.ip, '192.168.1.42');
      expect(parsed.port, 8080);

      expect(
        () => PairingPayload.parseJsonString('not json'),
        throwsA(isA<InvalidPairingPayloadException>()),
      );
      expect(
        () => PairingPayload.parseJsonString(jsonEncode({
          ...payload.toJson(),
          'port': 99999,
        })),
        throwsA(isA<InvalidPairingPayloadException>()),
      );
      expect(
        () => PairingPayload.parseJsonString(jsonEncode({
          ...payload.toJson(),
          'cert_fingerprint': 'deadbeef',
        })),
        throwsA(isA<InvalidPairingPayloadException>()),
      );
    });

    test('filters loopback and virtual interface names', () {
      expect(isLikelyLanInterfaceName('lo'), isFalse);
      expect(isLikelyLanInterfaceName('docker0'), isFalse);
      expect(isLikelyLanInterfaceName('veth1234'), isFalse);
      expect(isLikelyLanInterfaceName('virbr0'), isFalse);
      expect(isLikelyLanInterfaceName('br-abc123'), isFalse);
      expect(isLikelyLanInterfaceName('wlan0'), isTrue);
      expect(isLikelyLanInterfaceName('wlp2s0'), isTrue);
      expect(isLikelyLanInterfaceName('enp3s0'), isTrue);
    });
  });

  group('LaptopServer HTTPS, Pinning, Auth & Loopback Guard', () {
    late Directory tempRoot;
    late BlobStorage storage;
    late AppDatabase db;
    late LaptopServer server;
    late PairingService pairingService;
    late PairingPayload pairingPayload;
    HttpOverrides? previousHttpOverrides;

    setUp(() async {
      previousHttpOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      tempRoot = await Directory.systemTemp.createTemp('lv_srv_test_');
      storage = BlobStorage(rootDir: tempRoot);
      await storage.init();
      db = AppDatabase.inMemory();
      await db.vaultDao.ensureInitialized(defaultRole: DeviceRole.laptop);

      server = LaptopServer(
        db: db,
        blobStorage: storage,
        port: 0,
        loopbackPort: 0,
        bindAddress: InternetAddress.loopbackIPv4,
      );
      await server.start(startLoopback: true);

      pairingService = PairingService(db: db, blobStorage: storage);
      pairingPayload = await pairingService.getOrCreateLaptopPairingPayload(
        ip: '127.0.0.1',
        port: server.boundPort!,
      );
    });

    tearDown(() async {
      await server.stop();
      await db.close();
      if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
      HttpOverrides.global = previousHttpOverrides;
    });

    test('/health returns 200 when sync ON and 503 when sync OFF', () async {
      final ok = await PairingService.probeHealthPinned(
        host: '127.0.0.1',
        port: server.boundPort!,
        expectedFingerprint: pairingPayload.certFingerprint,
      );
      expect(ok.reachable, isTrue);
      expect(ok.syncEnabled, isTrue);
      expect(ok.statusCode, 200);
      expect(ok.deviceId, pairingPayload.deviceId);

      await db.vaultDao.setSyncEnabled(false);

      final paused = await PairingService.probeHealthPinned(
        host: '127.0.0.1',
        port: server.boundPort!,
        expectedFingerprint: pairingPayload.certFingerprint,
      );
      expect(paused.reachable, isTrue);
      expect(paused.syncEnabled, isFalse);
      expect(paused.statusCode, 503);
    });

    test('pinned HttpClient rejects mismatched certificate fingerprint',
        () async {
      final wrongPin = 'f' * 64;
      final res = await PairingService.probeHealthPinned(
        host: '127.0.0.1',
        port: server.boundPort!,
        expectedFingerprint: wrongPin,
      );
      expect(res.reachable, isFalse);
      expect(res.error, contains('TLS'));
    });

    test('Bearer auth middleware protects /sync/* and /blobs/*', () async {
      final client = TlsManager.createPinnedHttpClient(
        pairingPayload.certFingerprint,
      );
      try {
        // Missing token -> 401
        final noAuthReq = await client.postUrl(
          Uri(
            scheme: 'https',
            host: '127.0.0.1',
            port: server.boundPort!,
            path: '/sync/commands',
          ),
        );
        final noAuthRes = await noAuthReq.close();
        expect(noAuthRes.statusCode, 401);
        await noAuthRes.drain<void>();

        // Wrong token -> 401
        final badAuthReq = await client.postUrl(
          Uri(
            scheme: 'https',
            host: '127.0.0.1',
            port: server.boundPort!,
            path: '/sync/manifest',
          ),
        );
        badAuthReq.headers.set('Authorization', 'Bearer ${'0' * 64}');
        final badAuthRes = await badAuthReq.close();
        expect(badAuthRes.statusCode, 401);
        await badAuthRes.drain<void>();

        // Valid token -> passes auth (200 now that Phase 5 wired /sync/commands)
        final validReq = await client.postUrl(
          Uri(
            scheme: 'https',
            host: '127.0.0.1',
            port: server.boundPort!,
            path: '/sync/commands',
          ),
        );
        validReq.headers.set('Authorization', 'Bearer ${pairingPayload.token}');
        validReq.add(utf8.encode('{}'));
        final validRes = await validReq.close();
        expect(validRes.statusCode, 200);
        await validRes.drain<void>();

        // Invalid blob hash -> 400 after auth passes
        final badHashReq = await client.putUrl(
          Uri(
            scheme: 'https',
            host: '127.0.0.1',
            port: server.boundPort!,
            path: '/blobs/notahash',
          ),
        );
        badHashReq.headers
            .set('Authorization', 'Bearer ${pairingPayload.token}');
        final badHashRes = await badHashReq.close();
        expect(badHashRes.statusCode, 400);
        await badHashRes.drain<void>();
      } finally {
        client.close(force: true);
      }
    });

    test('loopback listener rejects foreign Origin header (CSRF guard)',
        () async {
      final client = HttpClient();
      try {
        final req = await client.postUrl(
          Uri(
            scheme: 'http',
            host: '127.0.0.1',
            port: server.boundLoopbackPort!,
            path: '/local/import-screenshot',
          ),
        );
        req.headers.set('Origin', 'https://evil.example.com');
        final res = await req.close();
        expect(res.statusCode, 403);
        await res.drain<void>();
      } finally {
        client.close(force: true);
      }
    });

    testWidgets('Laptop pairing modal renders QR code and token controls',
        (tester) async {
      tester.view.physicalSize = const Size(1024, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            blobStorageProvider.overrideWithValue(storage),
            laptopServerProvider.overrideWithValue(server),
          ],
          child: MaterialApp(
            theme: NotionTheme.build(Brightness.light),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => showSettingsPairingModal(context),
                    child: const Text('Open Pairing'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Pairing'));
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 25));
        if (find.byKey(const Key('pairing_qr_view')).evaluate().isNotEmpty) {
          break;
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      await tester.pumpAndSettle();

      expect(find.text('Settings • Pair Phone'), findsOneWidget);
      expect(find.byKey(const Key('pairing_qr_view')), findsOneWidget);
      expect(find.byKey(const Key('copy_pairing_json_btn')), findsOneWidget);
      expect(find.byKey(const Key('regenerate_token_btn')), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    });
  });
}
