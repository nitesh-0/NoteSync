import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localvault/core/constants.dart';
import 'package:localvault/core/storage/app_database.dart';
import 'package:localvault/core/storage/blob_storage.dart';
import 'package:localvault/core/utils/file_utils.dart';
import 'package:localvault/features/vault/models/page_document.dart';
import 'package:localvault/features/vault/vault_providers.dart';
import 'package:localvault/features/vault/vault_service.dart';
import 'package:localvault/features/vault/widgets/sync_status_bar.dart';
import 'package:localvault/main.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

void main() {
  group('file_utils', () {
    test('sanitizeDisplayName strips traversal and unsafe characters', () {
      expect(sanitizeDisplayName('../../etc/passwd'), 'passwd');
      expect(sanitizeDisplayName('my:bad*file?.md'), 'my_bad_file_.md');
      expect(sanitizeDisplayName('   '), 'Untitled');
      expect(ensureMarkdownExtension('Design Doc'), 'Design Doc.md');
      expect(ensureMarkdownExtension('Notes.MD'), 'Notes.MD');
      expect(displayPageTitle('Notes.md', isNote: true), 'Notes');
      expect(displayPageTitle('photo.png', isNote: false), 'photo.png');
    });

    test('detectMimeType and image/pdf helpers', () {
      expect(detectMimeType('photo.png'), 'image/png');
      expect(detectMimeType('spec.pdf'), 'application/pdf');
      expect(isImageMimeType('image/jpeg'), isTrue);
      expect(isImageMimeType('application/pdf'), isFalse);
      expect(isPdfMimeType('application/pdf'), isTrue);
    });

    test('prepareTempPreviewCopy copies blob outside blobs/', () async {
      final root = await Directory.systemTemp.createTemp('lv_preview_test_');
      final tempOut = await Directory.systemTemp.createTemp('lv_temp_out_');
      final storage = BlobStorage(rootDir: root);
      await storage.init();
      final db = AppDatabase.inMemory();

      try {
        final content = Uint8List.fromList(utf8.encode('%PDF-1.4 fake'));
        final written = await storage.writeBytes(content);
        final item = await db.vaultDao.createFile(
          name: 'report.pdf',
          blobHash: written.hash,
          sizeBytes: written.sizeBytes,
          mimeType: 'application/pdf',
        );

        final copy = await prepareTempPreviewCopy(
          storage,
          item,
          tempRootOverride: tempOut,
        );
        expect(await copy.exists(), isTrue);
        expect(p.isWithin(storage.blobsDir.path, copy.path), isFalse);
        expect(await copy.readAsBytes(), content);
      } finally {
        await db.close();
        if (await root.exists()) await root.delete(recursive: true);
        if (await tempOut.exists()) await tempOut.delete(recursive: true);
      }
    });
  });

  group('PageDocument block parser & serializer', () {
    test('round-trips free text, headings, todos, callouts, divider & embeds',
        () {
      const sample = '''# Project Brief
Free-form thoughts anywhere on the page.
## Goals
- Ship offline sync
- [x] Build storage layer
- [ ] Polish UI
> Local-first always
---
![sketch.png](localvault://abc-123)
[spec.pdf](localvault://def-456)''';

      final blocks = PageDocument.parse(sample);
      expect(blocks.map((b) => b.type).toList(), [
        PageBlockType.heading1,
        PageBlockType.text,
        PageBlockType.heading2,
        PageBlockType.bullet,
        PageBlockType.todo,
        PageBlockType.todo,
        PageBlockType.callout,
        PageBlockType.divider,
        PageBlockType.image,
        PageBlockType.file,
      ]);
      expect(blocks[4].checked, isTrue);
      expect(blocks[5].checked, isFalse);
      expect(blocks[8].refItemId, 'abc-123');
      expect(blocks[9].refName, 'spec.pdf');
      expect(PageDocument.serialize(blocks), sample);
    });

    test('empty note always parses to one editable text block', () {
      final blocks = PageDocument.parse('');
      expect(blocks.length, 1);
      expect(blocks.first.type, PageBlockType.text);
      expect(blocks.first.text, '');
    });
  });

  group('FileImportService & VaultService', () {
    late Directory tempRoot;
    late Directory sourceDir;
    late BlobStorage storage;
    late AppDatabase db;
    late VaultService vaultService;
    late FileImportService importService;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('lv_import_root_');
      sourceDir = await Directory.systemTemp.createTemp('lv_import_src_');
      storage = BlobStorage(rootDir: tempRoot);
      await storage.init();
      db = AppDatabase.inMemory();
      vaultService = VaultService(dao: db.vaultDao, blobStorage: storage);
      importService =
          FileImportService(dao: db.vaultDao, blobStorage: storage);
    });

    tearDown(() async {
      await db.close();
      if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
      if (await sourceDir.exists()) await sourceDir.delete(recursive: true);
    });

    test('imports arbitrary file with detected MIME type into BlobStorage',
        () async {
      final pngBytes = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
      ]);
      final srcFile = File(p.join(sourceDir.path, 'diagram.png'));
      await srcFile.writeAsBytes(pngBytes);

      final folder = await vaultService.createFolder(name: 'Assets');
      final imported = await importService.importFromPath(
        filePath: srcFile.path,
        parentId: folder.id,
      );

      expect(imported.type, ItemType.file);
      expect(imported.parentId, folder.id);
      expect(imported.mimeType, 'image/png');
      expect(imported.sizeBytes, pngBytes.length);
      expect(await storage.readBlob(imported.blobHash!), pngBytes);
    });

    test('buildBreadcrumbPath orders root to leaf', () async {
      final f1 = await vaultService.createFolder(name: 'Work');
      final f2 = await vaultService.createFolder(name: 'Specs', parentId: f1.id);
      final note = await vaultService.createNote(name: 'API', parentId: f2.id);

      final all = await db.vaultDao.getAllItems();
      final crumbs = buildBreadcrumbPath(all, note.id);
      expect(crumbs.map((e) => e.name).toList(), ['Work', 'Specs', 'API.md']);
    });
  });

  group('Notion UI Widget Tests', () {
    late Directory tempRoot;
    late BlobStorage storage;
    late AppDatabase db;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('lv_ui_test_');
      storage = BlobStorage(rootDir: tempRoot);
      await storage.init();
      db = AppDatabase.inMemory();
      await db.vaultDao.ensureInitialized(defaultRole: DeviceRole.laptop);
    });

    tearDown(() async {
      await db.close();
      if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
    });

    Future<void> pumpUntil(
      WidgetTester tester,
      Future<bool> Function() condition, {
      int maxAttempts = 50,
    }) async {
      for (var i = 0; i < maxAttempts; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        final done = await tester.runAsync(condition);
        if (done == true) {
          await tester.pump();
          return;
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
    }

    testWidgets('Top sync toggle persists state and updates status label',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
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
          child: const LocalVaultApp(),
        ),
      );
      await pumpUntil(
        tester,
        () async => find
            .byKey(const Key('note_editor_textfield'))
            .evaluate()
            .isNotEmpty,
      );
      await tester.pumpAndSettle();

      expect(find.text('Offline'), findsOneWidget);
      await tester.tap(find.byKey(const Key('top_sync_toggle')));
      await tester.pumpAndSettle();

      expect(find.text('Sync Paused'), findsOneWidget);
      expect(await db.vaultDao.isSyncEnabled(), isFalse);

      await tester.tap(find.byKey(const Key('sync_now_button')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Sync is paused'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    });

    testWidgets(
        'Home is editable; nested sub-page created via 9-dots handle & autosaves',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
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
          child: const LocalVaultApp(),
        ),
      );
      await pumpUntil(
        tester,
        () async => find
            .byKey(const Key('note_editor_textfield'))
            .evaluate()
            .isNotEmpty,
      );
      await tester.pumpAndSettle();

      // Confirm New folder button is removed.
      expect(find.text('New folder'), findsNothing);

      // Write directly on Home page!
      await tester.enterText(
        find.byKey(const Key('note_editor_textfield')),
        'Welcome to my Home page.',
      );
      await tester.pump(const Duration(milliseconds: 950));
      await pumpUntil(tester, () async {
        final items = await db.vaultDao.getAllItems();
        final home = items.where((e) => e.name == 'Home').firstOrNull;
        return home != null && home.version >= 2;
      });

      // Open 9-dots menu on Home and create a nested sub-page inside Home.
      await tester.tap(find.byKey(const Key('page_dots_menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('dots_action_page')));
      await pumpUntil(tester, () async {
        final items = await db.vaultDao.getAllItems();
        return items.any((e) => e.name == 'Untitled');
      });
      await pumpUntil(
        tester,
        () async => find
            .byKey(const Key('page_title_field'))
            .evaluate()
            .isNotEmpty,
      );
      await tester.pumpAndSettle();

      // Rename sub-page inline via big H1 title and write free text.
      await tester.enterText(
        find.byKey(const Key('page_title_field')),
        'Architecture Notes',
      );
      await tester.enterText(
        find.byKey(const Key('note_editor_textfield')),
        'Pure offline-first free writing.',
      );
      await tester.pump(const Duration(milliseconds: 950));
      await pumpUntil(tester, () async {
        final items = await db.vaultDao.getAllItems();
        final page =
            items.where((e) => e.name == 'Architecture Notes').firstOrNull;
        return page != null && page.version >= 3;
      });
      await tester.pumpAndSettle();

      final verification = await tester.runAsync(() async {
        final items = await db.vaultDao.getAllItems();
        final home = items.firstWhere((e) => e.name == 'Home');
        final page = items.firstWhere((e) => e.name == 'Architecture Notes');
        return (
          parentMatchesHome: page.parentId == home.id,
          homeText: await storage.readBlobText(home.blobHash!),
          subText: await storage.readBlobText(page.blobHash!),
        );
      });
      expect(verification!.parentMatchesHome, isTrue);
      expect(verification.homeText, 'Welcome to my Home page.');
      expect(verification.subText, 'Pure offline-first free writing.');

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    });

    testWidgets('Narrow screen uses Drawer instead of persistent sidebar',
        (tester) async {
      tester.view.physicalSize = const Size(412, 915);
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
          child: const LocalVaultApp(),
        ),
      );
      await pumpUntil(
        tester,
        () async => find
            .byKey(const Key('note_editor_textfield'))
            .evaluate()
            .isNotEmpty,
      );
      await tester.pumpAndSettle();

      expect(find.text('PAGES'), findsNothing);
      await tester.tap(find.byTooltip('Open menu'));
      await tester.pumpAndSettle();
      expect(find.text('PAGES'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    });
  });
}
