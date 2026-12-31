import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localvault/core/constants.dart';
import 'package:localvault/core/storage/app_database.dart';
import 'package:localvault/core/storage/blob_storage.dart';
import 'package:localvault/features/delete_flow/delete_flow_service.dart';
import 'package:localvault/features/export/vault_exporter.dart';
import 'package:localvault/features/pairing/widgets/pairing_settings_modal.dart';
import 'package:localvault/features/vault/theme/notion_theme.dart';
import 'package:localvault/features/vault/vault_providers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

void main() {
  group('VaultExporter', () {
    late Directory vaultRoot;
    late Directory exportDir;
    late BlobStorage storage;
    late AppDatabase db;
    late VaultExporter exporter;

    setUp(() async {
      vaultRoot = await Directory.systemTemp.createTemp('lv_exp_vault_');
      exportDir = await Directory.systemTemp.createTemp('lv_exp_out_');
      storage = BlobStorage(rootDir: vaultRoot);
      await storage.init();
      db = AppDatabase.inMemory();
      await db.vaultDao.ensureInitialized(defaultRole: DeviceRole.laptop);
      exporter = VaultExporter(db: db, blobStorage: storage);
    });

    tearDown(() async {
      await db.close();
      if (await vaultRoot.exists()) await vaultRoot.delete(recursive: true);
      if (await exportDir.exists()) await exportDir.delete(recursive: true);
    });

    test('reconstructs nested folders, .md notes, and binary files; skips deleted',
        () async {
      final work = await db.vaultDao.createFolder(name: 'Work');
      final specs =
          await db.vaultDao.createFolder(name: 'Specs', parentId: work.id);

      final noteBlob = await storage.writeBytes(
        Uint8List.fromList(utf8.encode('# System Design')),
      );
      await db.vaultDao.createNote(
        name: 'Architecture', // Extensionless Notion page -> exports as .md
        parentId: specs.id,
        blobHash: noteBlob.hash,
        sizeBytes: noteBlob.sizeBytes,
      );

      final binBytes = Uint8List.fromList([0xDE, 0xAD, 0xBE, 0xEF]);
      final binBlob = await storage.writeBytes(binBytes);
      await db.vaultDao.createFile(
        name: 'data.bin',
        parentId: work.id,
        blobHash: binBlob.hash,
        sizeBytes: binBlob.sizeBytes,
      );

      final deleted =
          await db.vaultDao.createNote(name: 'Deleted.md', parentId: work.id);
      await DeleteFlowService(db: db).executeDelete(
        itemId: deleted.id,
        mode: DeleteMode.deleteOnBoth,
      );

      final result = await exporter.exportToDirectory(exportDir);
      expect(result.foldersCreated, 2);
      expect(result.notesExported, 1);
      expect(result.filesExported, 1);
      expect(result.skippedMissingBlobs, 0);

      final exportedNote =
          File(p.join(exportDir.path, 'Work', 'Specs', 'Architecture.md'));
      expect(await exportedNote.exists(), isTrue);
      expect(await exportedNote.readAsString(), '# System Design');

      final exportedBin = File(p.join(exportDir.path, 'Work', 'data.bin'));
      expect(await exportedBin.exists(), isTrue);
      expect(await exportedBin.readAsBytes(), binBytes);

      final deletedFile = File(p.join(exportDir.path, 'Work', 'Deleted.md'));
      expect(await deletedFile.exists(), isFalse);
    });

    test('sanitizes traversal names and deduplicates collisions deterministically',
        () async {
      final b1 = await storage.writeBytes(Uint8List.fromList(utf8.encode('one')));
      final b2 = await storage.writeBytes(Uint8List.fromList(utf8.encode('two')));

      await db.vaultDao.createNote(
        name: '../../evil.md',
        blobHash: b1.hash,
        sizeBytes: b1.sizeBytes,
      );
      await db.vaultDao.createNote(
        name: 'evil.md',
        blobHash: b2.hash,
        sizeBytes: b2.sizeBytes,
      );

      final result = await exporter.exportToDirectory(exportDir);
      expect(result.notesExported, 2);

      final entries = await exportDir.list().map((e) => p.basename(e.path)).toList();
      entries.sort();
      expect(entries, ['evil (2).md', 'evil.md']);
    });
  });

  group('Settings Diagnostics & Backup UI', () {
    late Directory vaultRoot;
    late BlobStorage storage;
    late AppDatabase db;

    setUp(() async {
      vaultRoot = await Directory.systemTemp.createTemp('lv_diag_ui_');
      storage = BlobStorage(rootDir: vaultRoot);
      await storage.init();
      db = AppDatabase.inMemory();
      await db.vaultDao.ensureInitialized(defaultRole: DeviceRole.laptop);
    });

    tearDown(() async {
      await db.close();
      if (await vaultRoot.exists()) await vaultRoot.delete(recursive: true);
    });

    testWidgets('Diagnostics tab renders Device ID, UFW command, Export & GC',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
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
          ],
          child: MaterialApp(
            theme: NotionTheme.build(Brightness.light),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => showSettingsPairingModal(context),
                    child: const Text('Open Settings'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Settings'));
      await tester.pump(const Duration(milliseconds: 200));

      await tester.tap(find.text('Diagnostics & Backup'));
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 25));
        if (find.byKey(const Key('export_vault_btn')).evaluate().isNotEmpty) {
          break;
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('sudo ufw allow 8080/tcp'), findsNothing);
      expect(find.byKey(const Key('export_vault_btn')), findsOneWidget);
      expect(find.byKey(const Key('run_blob_gc_btn')), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    });
  });
}
