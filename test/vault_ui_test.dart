import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localvault/core/constants.dart';
import 'package:localvault/core/storage/app_database.dart';
import 'package:localvault/core/storage/blob_storage.dart';
import 'package:localvault/core/utils/file_utils.dart';
import 'package:localvault/features/vault/models/page_document.dart';
import 'package:localvault/features/vault/vault_providers.dart';
import 'package:localvault/features/vault/vault_service.dart';
import 'package:localvault/features/vault/widgets/note_editor_pane.dart';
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
### Sub-goal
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
        PageBlockType.heading3,
        PageBlockType.bullet,
        PageBlockType.todo,
        PageBlockType.todo,
        PageBlockType.callout,
        PageBlockType.divider,
        PageBlockType.image,
        PageBlockType.file,
      ]);
      expect(blocks[5].checked, isTrue);
      expect(blocks[6].checked, isFalse);
      expect(blocks[9].refItemId, 'abc-123');
      expect(blocks[10].refName, 'spec.pdf');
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

      expect(find.text('Offline'), findsNothing);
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

      // Non-empty text lines must NOT show the 9-dots menu handle.
      expect(find.byKey(const Key('page_dots_menu')), findsNothing);

      // Press Enter to create a new empty line below, where the 9-dots handle appears.
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.apps_rounded), findsOneWidget);

      // Open 9-dots menu on the new empty line and create a nested sub-page.
      await tester.tap(find.byIcon(Icons.apps_rounded));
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
      expect(
        verification.homeText,
        startsWith('Welcome to my Home page.\n[Untitled](localvault://'),
      );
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

      expect(find.byKey(const Key('nav_home_btn')), findsNothing);
      await tester.tap(find.byTooltip('Open menu'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nav_home_btn')), findsOneWidget);
      expect(find.text('New page'), findsNothing);
      expect(find.text('PAGES'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    });

    testWidgets(
        'Selecting text shows floating Turn-Into toolbar and converts to Heading 2',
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

      final fieldFinder = find.byKey(const Key('note_editor_textfield'));
      await tester.enterText(fieldFinder, 'Important Section');
      await tester.pump();

      final tf = tester.widget<TextField>(fieldFinder);
      tf.controller!.selection =
          const TextSelection(baseOffset: 0, extentOffset: 17);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('selection_format_toolbar')), findsOneWidget);
      await tester.tap(find.byKey(const Key('turn_into_heading2')));
      await tester.pump(const Duration(milliseconds: 950));
      await pumpUntil(tester, () async {
        final items = await db.vaultDao.getAllItems();
        final home = items.where((e) => e.name == 'Home').firstOrNull;
        return home != null && home.version >= 2;
      });

      final saved = await tester.runAsync(() async {
        final items = await db.vaultDao.getAllItems();
        final home = items.firstWhere((e) => e.name == 'Home');
        return storage.readBlobText(home.blobHash!);
      });
      expect(saved, '## Important Section');

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    });

    testWidgets(
        'Outer page only shows immediate child page, never grandchildren',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.runAsync(() async {
        final homeBlob = await storage.writeBytes(Uint8List(0));
        final home = await db.vaultDao.createNote(
          name: 'Home',
          blobHash: homeBlob.hash,
          sizeBytes: 0,
        );
        await db.vaultDao.setSetting('home_page_id', home.id);
        final child = await db.vaultDao.createNote(
          name: 'OuterChild',
          parentId: home.id,
          blobHash: homeBlob.hash,
          sizeBytes: 0,
        );
        await db.vaultDao.createNote(
          name: 'DeepGrandchild',
          parentId: child.id,
          blobHash: homeBlob.hash,
          sizeBytes: 0,
        );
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
        () async => find.text('OuterChild').evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();

      // Home shows ONLY immediate child, NOT grandchild.
      expect(find.text('OuterChild'), findsOneWidget);
      expect(find.text('DeepGrandchild'), findsNothing);

      // Entering OuterChild reveals DeepGrandchild!
      await tester.tap(find.text('OuterChild'));
      await pumpUntil(
        tester,
        () async => find.text('DeepGrandchild').evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();
      expect(find.text('DeepGrandchild'), findsOneWidget);

      // Enter DeepGrandchild and test top-bar Back button returns to OuterChild.
      await tester.tap(find.text('DeepGrandchild'));
      await pumpUntil(
        tester,
        () async {
          final tf = find.byKey(const Key('page_title_field'));
          if (tf.evaluate().isEmpty) return false;
          return tester.widget<TextField>(tf).controller?.text ==
              'DeepGrandchild';
        },
      );
      await pumpUntil(
        tester,
        () async => find
            .byKey(const Key('note_editor_textfield'))
            .evaluate()
            .isNotEmpty,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('top_back_btn')), findsOneWidget);
      await tester.tap(find.byKey(const Key('top_back_btn')));
      await pumpUntil(
        tester,
        () async {
          final tf = find.byKey(const Key('page_title_field'));
          if (tf.evaluate().isEmpty) return false;
          return tester.widget<TextField>(tf).controller?.text == 'OuterChild';
        },
      );
      await tester.pumpAndSettle();
      expect(find.text('DeepGrandchild'), findsOneWidget);

      // Pages with empty text & child pages open cleanly with NO stuck blank line
      // and NO 9-dots icon next to the title.
      expect(find.byKey(const Key('note_editor_textfield')), findsNothing);
      expect(find.byKey(const Key('page_dots_menu')), findsNothing);

      // Pressing Enter in the title creates a fresh writing line; Backspace
      // deletes that empty line itself cleanly (does NOT jump back to title).
      await tester.tap(find.byKey(const Key('page_title_field')));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('note_editor_textfield')), findsOneWidget);

      await tester.tap(find.byKey(const Key('note_editor_textfield')));
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('note_editor_textfield')), findsNothing);
      final titleField = tester.widget<TextField>(
        find.byKey(const Key('page_title_field')),
      );
      expect(titleField.focusNode!.hasFocus, isFalse);
      expect(find.byKey(const Key('page_dots_menu')), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    });

    testWidgets(
        'Clicking below a child image creates a new text line BELOW the image',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final pngBytes = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
        0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
        0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
        0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
        0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
        0x42, 0x60, 0x82,
      ]);

      await tester.runAsync(() async {
        final homeBlob = await storage.writeBytes(Uint8List(0));
        final home = await db.vaultDao.createNote(
          name: 'Home',
          blobHash: homeBlob.hash,
          sizeBytes: 0,
        );
        await db.vaultDao.setSetting('home_page_id', home.id);

        final imgBlob = await storage.writeBytes(pngBytes);
        await db.vaultDao.createFile(
          name: 'shot.png',
          parentId: home.id,
          blobHash: imgBlob.hash,
          sizeBytes: imgBlob.sizeBytes,
          mimeType: 'image/png',
        );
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
      final editorImage = find.descendant(
        of: find.byType(NoteEditorPane),
        matching: find.byType(Image),
      );
      await pumpUntil(
        tester,
        () async => editorImage.evaluate().isNotEmpty,
      );
      await tester.pump(const Duration(milliseconds: 100));

      final imgBottomY = tester.getBottomLeft(editorImage).dy;

      // Click empty space BELOW the image.
      await tester.tapAt(Offset(640, imgBottomY + 60));
      await tester.pump(const Duration(milliseconds: 100));

      // The new text line is inserted at index 1 (BELOW the image at index 0),
      // so the page now has exactly 2 TextFields: Title + new line below image.
      final editorFields = find.byType(TextField);
      expect(editorFields, findsNWidgets(2));
      final newFieldTopY = tester.getTopLeft(editorFields.last).dy;
      expect(newFieldTopY, greaterThan(imgBottomY));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    });

    testWidgets(
        'Clicking below a child page on Home creates a new text line BELOW it',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.runAsync(() async {
        final emptyBlob = await storage.writeBytes(Uint8List(0));
        final home = await db.vaultDao.createNote(
          name: 'Home',
          blobHash: emptyBlob.hash,
          sizeBytes: 0,
        );
        await db.vaultDao.setSetting('home_page_id', home.id);
        await db.vaultDao.createNote(
          name: 'TestOne',
          parentId: home.id,
          blobHash: emptyBlob.hash,
          sizeBytes: 0,
        );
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
        () async => find.text('TestOne').evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();

      final childBottomY = tester.getBottomLeft(find.text('TestOne')).dy;

      // Click anywhere in the blank canvas below the child page.
      await tester.tapAt(Offset(640, childBottomY + 120));
      await tester.pump(const Duration(milliseconds: 100));

      final editorFields = find.byType(TextField);
      expect(editorFields, findsNWidgets(2)); // Title + new line below TestOne
      final newFieldTopY = tester.getTopLeft(editorFields.last).dy;
      expect(newFieldTopY, greaterThan(childBottomY));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    });

    testWidgets(
        'Title stays single-line and pressing Enter creates a text line below',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.runAsync(() async {
        final blob = await storage.writeBytes(
          Uint8List.fromList('Existing body'.codeUnits),
        );
        final home = await db.vaultDao.createNote(
          name: 'Home',
          blobHash: blob.hash,
          sizeBytes: blob.sizeBytes,
        );
        await db.vaultDao.setSetting('home_page_id', home.id);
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
        () async =>
            find.byKey(const Key('page_title_field')).evaluate().isNotEmpty,
      );
      await tester.pumpAndSettle();

      final titleFinder = find.byKey(const Key('page_title_field'));
      final titleWidget = tester.widget<TextField>(titleFinder);
      expect(titleWidget.maxLines, 1);

      await tester.tap(titleFinder);
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();

      // Title still has no newline; a new empty text line was inserted above body.
      expect(titleWidget.controller!.text, 'Home');
      final firstLine = tester.widget<TextField>(
        find.byKey(const Key('note_editor_textfield')),
      );
      expect(firstLine.controller!.text, isEmpty);
      expect(firstLine.focusNode!.hasFocus, isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    });

    test(
        'ensureHomePage handles synced duplicate Home notes without cycling',
        () async {
      final service = VaultService(dao: db.vaultDao, blobStorage: storage);
      final emptyBlob = await storage.writeBytes(Uint8List(0));
      final homeA = await db.vaultDao.createNote(
        name: 'Home',
        parentId: null,
        blobHash: emptyBlob.hash,
        sizeBytes: 0,
      );
      final homeB = await db.vaultDao.createNote(
        name: 'Home',
        parentId: null,
        blobHash: emptyBlob.hash,
        sizeBytes: 0,
      );
      // Simulate peer nesting homeA under homeB.
      await db.vaultDao.moveItem(homeA.id, homeB.id);
      await db.vaultDao.setSetting('home_page_id', homeA.id);

      final resolved = await service.ensureHomePage();
      expect(resolved.id, homeB.id);
      expect(resolved.parentId, isNull);
    });

    testWidgets(
        'Opening unmodified .md note with unembedded child image does not bump version',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final pngBytes = Uint8List.fromList([
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
        0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
        0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
        0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
        0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
        0x42, 0x60, 0x82,
      ]);

      late String noteId;
      late int initialVersion;
      await tester.runAsync(() async {
        final noteBlob = await storage.writeBytes(
          Uint8List.fromList('Hello'.codeUnits),
        );
        final note = await db.vaultDao.createNote(
          name: 'TestOne.md',
          blobHash: noteBlob.hash,
          sizeBytes: noteBlob.sizeBytes,
        );
        await db.vaultDao.setSetting('home_page_id', note.id);
        noteId = note.id;
        initialVersion = note.version;

        final imgBlob = await storage.writeBytes(pngBytes);
        await db.vaultDao.createFile(
          name: 'shot.png',
          parentId: note.id,
          blobHash: imgBlob.hash,
          sizeBytes: imgBlob.sizeBytes,
          mimeType: 'image/png',
        );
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
      final editorImage = find.descendant(
        of: find.byType(NoteEditorPane),
        matching: find.byType(Image),
      );
      await pumpUntil(
        tester,
        () async => editorImage.evaluate().isNotEmpty,
      );
      await tester.pump(const Duration(milliseconds: 200));

      // Dispose without editing anything.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 200));

      final after = await tester.runAsync(() => db.vaultDao.getItemById(noteId));
      expect(after!.version, initialVersion);
      expect(after.name, 'TestOne.md');
    });

    test('PageDocument round-trips independent image w/h/l/t bounds', () {
      const raw = '![photo.png](localvault://abc-123#w=420&h=240&l=36&t=28)';
      final blocks = PageDocument.parse(raw);
      expect(blocks, hasLength(1));
      expect(blocks.first.type, PageBlockType.image);
      expect(blocks.first.refItemId, 'abc-123');
      expect(blocks.first.width, 420);
      expect(blocks.first.height, 240);
      expect(blocks.first.leftOffset, 36);
      expect(blocks.first.topOffset, 28);
      expect(PageDocument.serialize(blocks), raw);
    });

    testWidgets(
        'Pressing Enter at start of written line inserts a blank line ABOVE it',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      late String homeId;
      await tester.runAsync(() async {
        final blob = await storage.writeBytes(
          Uint8List.fromList('Hi, Its Working now'.codeUnits),
        );
        final home = await db.vaultDao.createNote(
          name: 'Home',
          blobHash: blob.hash,
          sizeBytes: blob.sizeBytes,
        );
        await db.vaultDao.setSetting('home_page_id', home.id);
        homeId = home.id;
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

      await tester.tap(find.byKey(const Key('note_editor_textfield')));
      await tester.pump();
      final ctrl = tester
          .widget<TextField>(find.byKey(const Key('note_editor_textfield')))
          .controller!;
      ctrl.selection = const TextSelection.collapsed(offset: 0);
      await tester.pump();

      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump(const Duration(milliseconds: 950));
      await pumpUntil(tester, () async {
        final home = await db.vaultDao.getItemById(homeId);
        return home != null && home.version >= 2;
      });

      final saved = await tester.runAsync(() async {
        final home = await db.vaultDao.getItemById(homeId);
        return storage.readBlobText(home!.blobHash!);
      });
      expect(saved, '\nHi, Its Working now');

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    });

    testWidgets(
        'Notion Backspace: removes empty line above, merges non-empty lines, and reverts heading',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      late String homeId;
      await tester.runAsync(() async {
        final blob = await storage.writeBytes(
          Uint8List.fromList('Top\n\n# Bottom'.codeUnits),
        );
        final home = await db.vaultDao.createNote(
          name: 'Home',
          blobHash: blob.hash,
          sizeBytes: blob.sizeBytes,
        );
        await db.vaultDao.setSetting('home_page_id', home.id);
        homeId = home.id;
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
        () async => find.byType(TextField).evaluate().length == 4,
      );
      await tester.pumpAndSettle();

      // Focus "# Bottom" block (last TextField) at offset 0.
      final bottomFinder = find.byType(TextField).last;
      await tester.tap(bottomFinder);
      await tester.pump();
      tester.widget<TextField>(bottomFinder).controller!.selection =
          const TextSelection.collapsed(offset: 0);
      await tester.pump();

      // 1st Backspace: reverts Heading 1 -> plain Text (keeps "Bottom").
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNWidgets(4));

      // 2nd Backspace: deletes the empty line above -> moves "Bottom" up!
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNWidgets(3));

      // 3rd Backspace: merges "Bottom" onto the end of "Top" -> "TopBottom".
      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.pump(const Duration(milliseconds: 950));
      await pumpUntil(tester, () async {
        final home = await db.vaultDao.getItemById(homeId);
        return home != null && home.version >= 2;
      });

      final saved = await tester.runAsync(() async {
        final home = await db.vaultDao.getItemById(homeId);
        return storage.readBlobText(home!.blobHash!);
      });
      expect(saved, 'TopBottom');

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    });

    test('PageDocument round-trips numbered lists and soft text colors', () {
      const raw = '1. First<!--c:blue-->\n2. Second\n# Title<!--c:purple-->';
      final blocks = PageDocument.parse(raw);
      expect(blocks, hasLength(3));
      expect(blocks[0].type, PageBlockType.numbered);
      expect(blocks[0].text, 'First');
      expect(blocks[0].color, 'blue');
      expect(blocks[1].type, PageBlockType.numbered);
      expect(blocks[1].text, 'Second');
      expect(blocks[1].color, isNull);
      expect(blocks[2].type, PageBlockType.heading1);
      expect(blocks[2].text, 'Title');
      expect(blocks[2].color, 'purple');
      expect(PageDocument.serialize(blocks), raw);
    });
  });
}
