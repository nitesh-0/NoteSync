import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localvault/core/constants.dart';
import 'package:localvault/core/storage/app_database.dart';
import 'package:localvault/core/storage/blob_storage.dart';
import 'package:localvault/features/vault/vault_providers.dart';
import 'package:localvault/main.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late AppDatabase db;
  late Directory tempDir;
  late BlobStorage storage;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('lv_smoke_');
    storage = BlobStorage(rootDir: tempDir);
    await storage.init();
    db = AppDatabase.inMemory();
    await db.vaultDao.ensureInitialized(defaultRole: DeviceRole.laptop);
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets('LocalVaultApp boots with Notion-style split-pane workspace',
      (WidgetTester tester) async {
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
    // Let ensureHomePage() finish creating the editable Home page blob.
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 25));
      if (find.byKey(const Key('note_editor_textfield')).evaluate().isNotEmpty) {
        break;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    await tester.pumpAndSettle();

    expect(find.text('LocalVault'), findsWidgets);
    expect(find.text('PAGES'), findsNothing);
    expect(find.text('Home'), findsWidgets);
    expect(find.text('Offline'), findsOneWidget);
    expect(find.byIcon(Icons.apps_rounded), findsOneWidget);
    // Home is directly editable AND New folder is gone from the UI.
    expect(find.byKey(const Key('note_editor_textfield')), findsOneWidget);
    expect(find.text('New folder'), findsNothing);
    expect(find.text('Start writing your first page'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
  });
}
