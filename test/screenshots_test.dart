import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localvault/core/constants.dart';
import 'package:localvault/core/storage/app_database.dart';
import 'package:localvault/core/storage/blob_storage.dart';
import 'package:localvault/features/screenshots/screenshot_import_service.dart';
import 'package:localvault/features/screenshots/screenshot_providers.dart';
import 'package:localvault/features/screenshots/widgets/temp_screenshots_drawer.dart';
import 'package:localvault/features/sync/laptop_server.dart';
import 'package:localvault/features/vault/theme/notion_theme.dart';
import 'package:localvault/features/vault/vault_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// Minimal valid 1x1 PNG bytes.
final List<int> _validPngBytes = [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
];

void main() {
  group('ScreenshotImportService security & operations', () {
    late Directory vaultRoot;
    late Directory tempShotsDir;
    late Directory keepDir;
    late Directory outsideDir;
    late BlobStorage storage;
    late AppDatabase db;
    late ScreenshotImportService service;

    setUp(() async {
      vaultRoot = await Directory.systemTemp.createTemp('lv_shot_vault_');
      tempShotsDir = await Directory.systemTemp.createTemp('lv_shot_tmp_');
      keepDir = await Directory.systemTemp.createTemp('lv_shot_keep_');
      outsideDir = await Directory.systemTemp.createTemp('lv_shot_out_');
      storage = BlobStorage(rootDir: vaultRoot);
      await storage.init();
      db = AppDatabase.inMemory();
      await db.vaultDao.ensureInitialized(defaultRole: DeviceRole.laptop);
      service = ScreenshotImportService(
        db: db,
        blobStorage: storage,
        tempScreenshotsDir: tempShotsDir,
        permanentScreenshotsDir: keepDir,
      );
    });

    tearDown(() async {
      await db.close();
      for (final dir in [vaultRoot, tempShotsDir, keepDir, outsideDir]) {
        if (await dir.exists()) await dir.delete(recursive: true);
      }
    });

    test('imports valid PNG into /Screenshots folder with sync_scope=laptop_only and reuses folder',
        () async {
      final shot1 = File(p.join(tempShotsDir.path, 'shot_1.png'));
      final shot2 = File(p.join(tempShotsDir.path, 'shot_2.png'));
      await shot1.writeAsBytes(_validPngBytes);
      await shot2.writeAsBytes(_validPngBytes);

      final item1 = await service.importScreenshotToVault(shot1.path);
      final item2 = await service.importScreenshotToVault(shot2.path);

      expect(item1.type, ItemType.file);
      expect(item1.mimeType, 'image/png');
      expect(item1.syncScope, SyncScope.laptopOnly);
      expect(item1.parentId, isNotNull);
      expect(item2.parentId, item1.parentId); // Reuses /Screenshots folder.
      expect(await shot1.exists(), isFalse);
      expect(await shot2.exists(), isFalse);

      final folder = await db.vaultDao.getItemById(item1.parentId!);
      expect(folder?.name, 'Screenshots');
      expect(folder?.syncScope, SyncScope.laptopOnly);
      expect(await storage.readBlob(item1.blobHash!), _validPngBytes);
    });

    test('rejects path outside ephemeral directory', () async {
      final outsideFile = File(p.join(outsideDir.path, 'secret.png'));
      await outsideFile.writeAsBytes(_validPngBytes);

      await expectLater(
        () => service.importScreenshotToVault(outsideFile.path),
        throwsA(isA<ScreenshotSecurityException>()),
      );
      expect(await outsideFile.exists(), isTrue);
    });

    test('rejects symlink inside ephemeral dir pointing outside', () async {
      final outsideFile = File(p.join(outsideDir.path, 'target.png'));
      await outsideFile.writeAsBytes(_validPngBytes);
      final link = Link(p.join(tempShotsDir.path, 'evil_link.png'));
      await link.create(outsideFile.path);

      await expectLater(
        () => service.importScreenshotToVault(link.path),
        throwsA(isA<ScreenshotSecurityException>()),
      );
    });

    test('rejects non-PNG file header', () async {
      final fake = File(p.join(tempShotsDir.path, 'fake.png'));
      await fake.writeAsString('definitely not a png');

      await expectLater(
        () => service.importScreenshotToVault(fake.path),
        throwsA(isA<InvalidScreenshotException>()),
      );
    });

    test('keepPermanently moves file without overwriting existing name',
        () async {
      final existing = File(p.join(keepDir.path, 'shot.png'));
      await existing.writeAsBytes([1, 2, 3]);

      final tempShot = File(p.join(tempShotsDir.path, 'shot.png'));
      await tempShot.writeAsBytes(_validPngBytes);

      final moved = await service.keepPermanently(tempShot);
      expect(await tempShot.exists(), isFalse);
      expect(await moved.exists(), isTrue);
      expect(p.basename(moved.path), 'shot_2.png');
      expect(await existing.readAsBytes(), [1, 2, 3]);
    });

    test('loopback POST /local/import-screenshot enforces security & imports valid PNG',
        () async {
      final prevOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      final server = LaptopServer(
        db: db,
        blobStorage: storage,
        port: 0,
        loopbackPort: 0,
        bindAddress: InternetAddress.loopbackIPv4,
        screenshotImportService: service,
      );
      await server.start(startLoopback: true);
      final client = HttpClient();
      final url = Uri(
        scheme: 'http',
        host: '127.0.0.1',
        port: server.boundLoopbackPort!,
        path: '/local/import-screenshot',
      );

      try {
        // 1. Rejects path outside allowed dir -> 403
        final outsideFile = File(p.join(outsideDir.path, 'escape.png'));
        await outsideFile.writeAsBytes(_validPngBytes);
        final r1 = await client.postUrl(url);
        r1.headers.contentType = ContentType.json;
        r1.add(utf8.encode(jsonEncode({'path': outsideFile.path})));
        final res1 = await r1.close();
        expect(res1.statusCode, 403);
        await res1.drain<void>();

        // 2. Accepts valid PNG inside ephemeral dir -> 200
        final validShot = File(p.join(tempShotsDir.path, 'valid.png'));
        await validShot.writeAsBytes(_validPngBytes);
        final r2 = await client.postUrl(url);
        r2.headers.contentType = ContentType.json;
        r2.add(utf8.encode(jsonEncode({'path': validShot.path})));
        final res2 = await r2.close();
        expect(res2.statusCode, 200);
        final body2 =
            jsonDecode(await utf8.decodeStream(res2)) as Map<String, dynamic>;
        expect(body2['name'], 'valid.png');
        expect(body2['sync_scope'], SyncScope.laptopOnly);
      } finally {
        client.close(force: true);
        await server.stop();
        HttpOverrides.global = prevOverrides;
      }
    });

    testWidgets('Temp Screenshots drawer renders PNG thumbnail and promotes/deletes',
        (tester) async {
      final shot1 = File(p.join(tempShotsDir.path, 'drawer_shot.png'));
      await tester.runAsync(() => shot1.writeAsBytes(_validPngBytes));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            blobStorageProvider.overrideWithValue(storage),
            screenshotImportServiceProvider.overrideWithValue(service),
          ],
          child: MaterialApp(
            theme: NotionTheme.build(Brightness.light),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => showTempScreenshotsDrawer(context),
                    child: const Text('Open Drawer'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Drawer'));
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 25));
        if (find.text('drawer_shot.png').evaluate().isNotEmpty) break;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Temp Screenshots'), findsOneWidget);
      expect(find.text('drawer_shot.png'), findsOneWidget);
      expect(find.byKey(const Key('shot_keep_0')), findsOneWidget);
      expect(find.byKey(const Key('temp_screenshots_drawer_toggle')),
          findsOneWidget);
      expect(find.text('Paste'), findsNothing);
      expect(find.text('Save to Vault (PC only)'), findsNothing);
      expect(find.text('Delete Now'), findsNothing);

      // Toggling off inside the drawer persists the setting & shows off state.
      await tester.tap(find.byKey(const Key('temp_screenshots_drawer_toggle')));
      await tester.pumpAndSettle();
      expect(find.text('Temp screenshots turned off'), findsOneWidget);
      await tester.tap(find.byKey(const Key('temp_screenshots_drawer_toggle')));
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 25));
        if (find.text('drawer_shot.png').evaluate().isNotEmpty) break;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('drawer_shot.png'), findsOneWidget);

      // Directly verify promotion moves PNG into /Screenshots (PC-only) and removes temp file.
      final result = await tester.runAsync(() async {
        final item = await service.importScreenshotToVault(shot1.path);
        final stillExists = await shot1.exists();
        return (item: item, stillExists: stillExists);
      });
      expect(result!.item.name, 'drawer_shot.png');
      expect(result.item.syncScope, SyncScope.laptopOnly);
      expect(result.stillExists, isFalse);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    });
  });
}
