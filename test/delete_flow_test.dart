import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localvault/core/constants.dart';
import 'package:localvault/core/storage/app_database.dart';
import 'package:localvault/core/storage/blob_storage.dart';
import 'package:localvault/features/delete_flow/delete_flow_service.dart';
import 'package:localvault/features/delete_flow/widgets/delete_confirmation_dialog.dart';
import 'package:localvault/features/vault/vault_providers.dart';
import 'package:localvault/main.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('DeleteFlowService (unit)', () {
    late AppDatabase db;
    late VaultDao dao;
    late DeleteFlowService service;

    setUp(() async {
      db = AppDatabase.inMemory();
      dao = db.vaultDao;
      service = DeleteFlowService(db: db);
      await dao.ensureInitialized(defaultRole: DeviceRole.phone);
    });

    tearDown(() async {
      await db.close();
    });

    test('Option 1: Delete Here Only soft-deletes locally & queues SET_SCOPE_LOCAL_ONLY',
        () async {
      final note = await dao.createNote(name: 'PhoneNote.md');

      final result = await service.executeDelete(
        itemId: note.id,
        mode: DeleteMode.deleteHereOnly,
      );

      expect(result.deletedLocally, isTrue);
      expect(result.affectedItemIds, [note.id]);

      final updated = await dao.getItemById(note.id);
      expect(updated!.isDeleted, 1);
      expect(updated.syncScope, SyncScope.laptopOnly);
      expect(updated.version, 2);

      final cmds = await service.getAllCommands();
      expect(cmds.length, 1);
      expect(cmds.first.action, CommandAction.setScopeLocalOnly);
      expect(cmds.first.itemId, note.id);
      expect(cmds.first.targetDevice, DeviceRole.laptop);
      expect(cmds.first.status, CommandStatus.pending);
    });

    test('Option 1 on laptop sets sync_scope=phone_only & targets phone',
        () async {
      final note = await dao.createNote(name: 'LaptopNote.md');

      await service.executeDelete(
        itemId: note.id,
        mode: DeleteMode.deleteHereOnly,
        currentDeviceRoleOverride: DeviceRole.laptop,
      );

      final updated = await dao.getItemById(note.id);
      expect(updated!.isDeleted, 1);
      expect(updated.syncScope, SyncScope.phoneOnly);

      final cmds = await service.getAllCommands();
      expect(cmds.first.action, CommandAction.setScopeLocalOnly);
      expect(cmds.first.targetDevice, DeviceRole.phone);
    });

    test('Option 2: Delete on Other Device Only keeps local copy & queues DELETE_LOCAL',
        () async {
      final note = await dao.createNote(name: 'KeepOnPhone.md');

      final result = await service.executeDelete(
        itemId: note.id,
        mode: DeleteMode.deleteOnOtherOnly,
      );

      expect(result.deletedLocally, isFalse);

      final updated = await dao.getItemById(note.id);
      expect(updated!.isDeleted, 0);
      expect(updated.syncScope, SyncScope.phoneOnly);
      expect(updated.version, 2);

      final cmds = await service.getAllCommands();
      expect(cmds.length, 1);
      expect(cmds.first.action, CommandAction.deleteLocal);
      expect(cmds.first.itemId, note.id);
      expect(cmds.first.targetDevice, DeviceRole.laptop);
      expect(cmds.first.status, CommandStatus.pending);
    });

    test('Option 2 on laptop sets sync_scope=laptop_only & targets phone',
        () async {
      final note = await dao.createNote(name: 'KeepOnLaptop.md');

      await service.executeDelete(
        itemId: note.id,
        mode: DeleteMode.deleteOnOtherOnly,
        currentDeviceRoleOverride: DeviceRole.laptop,
      );

      final updated = await dao.getItemById(note.id);
      expect(updated!.isDeleted, 0);
      expect(updated.syncScope, SyncScope.laptopOnly);

      final cmds = await service.getAllCommands();
      expect(cmds.first.action, CommandAction.deleteLocal);
      expect(cmds.first.targetDevice, DeviceRole.phone);
    });

    test('Option 3: Delete on Both soft-deletes locally & queues DELETE_LOCAL',
        () async {
      final note = await dao.createNote(name: 'DeleteEverywhere.md');

      final result = await service.executeDelete(
        itemId: note.id,
        mode: DeleteMode.deleteOnBoth,
      );

      expect(result.deletedLocally, isTrue);

      final updated = await dao.getItemById(note.id);
      expect(updated!.isDeleted, 1);
      expect(updated.version, 2);

      final cmds = await service.getAllCommands();
      expect(cmds.length, 1);
      expect(cmds.first.action, CommandAction.deleteLocal);
      expect(cmds.first.targetDevice, DeviceRole.laptop);
      expect(cmds.first.status, CommandStatus.pending);
    });

    test('Nested folder cascade applies to all non-deleted descendants only',
        () async {
      final root = await dao.createFolder(name: 'Root');
      final sub = await dao.createFolder(name: 'Sub', parentId: root.id);
      final note = await dao.createNote(name: 'Doc.md', parentId: sub.id);
      final file = await dao.createFile(
        name: 'shot.png',
        blobHash: '0' * 64,
        sizeBytes: 12,
        parentId: sub.id,
      );
      final alreadyDeleted =
          await dao.createNote(name: 'Old.md', parentId: root.id);
      await service.executeDelete(
        itemId: alreadyDeleted.id,
        mode: DeleteMode.deleteOnBoth,
      );

      final result = await service.executeDelete(
        itemId: root.id,
        mode: DeleteMode.deleteOnOtherOnly,
      );

      expect(result.affectedItemIds.toSet(), {root.id, sub.id, note.id, file.id});
      for (final id in [root.id, sub.id, note.id, file.id]) {
        final item = await dao.getItemById(id);
        expect(item!.isDeleted, 0);
        expect(item.syncScope, SyncScope.phoneOnly);
      }

      final pending = await service.getPendingCommandsFor(DeviceRole.laptop);
      expect(
        pending.map((c) => c.itemId).toSet(),
        {root.id, sub.id, note.id, file.id, alreadyDeleted.id},
      );
      expect(
        pending.every((c) => c.action == CommandAction.deleteLocal),
        isTrue,
      );
    });

    test('Re-enable Sync resets scope to both, bumps version, and cancels pending delete',
        () async {
      final folder = await dao.createFolder(name: 'Private');
      final note = await dao.createNote(name: 'Secret.md', parentId: folder.id);

      await service.executeDelete(
        itemId: folder.id,
        mode: DeleteMode.deleteOnOtherOnly,
      );
      expect((await dao.getItemById(note.id))!.syncScope, SyncScope.phoneOnly);
      expect((await service.getAllCommands()).length, 2);

      await service.reEnableSync(folder.id);

      final fAfter = await dao.getItemById(folder.id);
      final nAfter = await dao.getItemById(note.id);
      expect(fAfter!.syncScope, SyncScope.both);
      expect(fAfter.version, 3);
      expect(nAfter!.syncScope, SyncScope.both);
      expect(nAfter.version, 3);
      expect(await service.getAllCommands(), isEmpty);
    });

    test('Supersedes previous pending command for same item and target device',
        () async {
      final note = await dao.createNote(name: 'Toggle.md');

      await service.executeDelete(
        itemId: note.id,
        mode: DeleteMode.deleteOnOtherOnly,
      );
      await service.executeDelete(
        itemId: note.id,
        mode: DeleteMode.deleteHereOnly,
      );

      final cmds = await service.getAllCommands();
      expect(cmds.length, 1);
      expect(cmds.first.action, CommandAction.setScopeLocalOnly);
    });

    test('markCommandsAcked updates status cleanly', () async {
      final note = await dao.createNote(name: 'AckMe.md');
      final res = await service.executeDelete(
        itemId: note.id,
        mode: DeleteMode.deleteOnBoth,
      );

      final updated = await service.markCommandsAcked(res.enqueuedCommandIds);
      expect(updated, 1);

      final pending = await service.getPendingCommandsFor(DeviceRole.laptop);
      expect(pending, isEmpty);

      final all = await service.getAllCommands();
      expect(all.single.status, CommandStatus.acked);
    });
  });

  group('Delete Flow UI Widgets', () {
    late Directory tempRoot;
    late BlobStorage storage;
    late AppDatabase db;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('lv_del_ui_');
      storage = BlobStorage(rootDir: tempRoot);
      await storage.init();
      db = AppDatabase.inMemory();
      await db.vaultDao.ensureInitialized(defaultRole: DeviceRole.laptop);
    });

    tearDown(() async {
      await db.close();
      if (await tempRoot.exists()) await tempRoot.delete(recursive: true);
    });

    testWidgets('3-Way Delete dialog shows device-aware options and returns mode',
        (tester) async {
      final note = await db.vaultDao.createNote(name: 'Draft.md');
      DeleteMode? selected;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  selected = await showThreeWayDeleteDialog(
                    context,
                    item: note,
                    currentDeviceRole: DeviceRole.phone,
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Delete Here Only'), findsOneWidget);
      expect(find.text('Delete from Laptop, Keep on Phone'), findsOneWidget);
      expect(find.text('Delete on Both Devices'), findsOneWidget);

      await tester.tap(find.byKey(const Key('delete_other_only_option')));
      await tester.pumpAndSettle();
      expect(selected, DeleteMode.deleteOnOtherOnly);
    });

    testWidgets('Pending Sync Queue Inspector modal lists pending and acked commands',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final service = DeleteFlowService(db: db);
      final note1 = await db.vaultDao.createNote(name: 'Keep.md');
      final note2 = await db.vaultDao.createNote(name: 'Done.md');
      await service.executeDelete(
        itemId: note1.id,
        mode: DeleteMode.deleteOnOtherOnly,
      );
      final r2 = await service.executeDelete(
        itemId: note2.id,
        mode: DeleteMode.deleteOnBoth,
      );
      await service.markCommandsAcked(r2.enqueuedCommandIds);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            blobStorageProvider.overrideWithValue(storage),
          ],
          child: const LocalVaultApp(),
        ),
      );
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 25));
        if (find
            .byKey(const Key('note_editor_textfield'))
            .evaluate()
            .isNotEmpty) {
          break;
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      await tester.pumpAndSettle();

      expect(find.text('Offline • 1 queued'), findsOneWidget);

      await tester.tap(find.byKey(const Key('status_pill_button')));
      await tester.pumpAndSettle();

      expect(find.text('Pending Sync Queue'), findsOneWidget);
      expect(find.text('1 pending'), findsOneWidget);
      expect(find.text('1 acked'), findsOneWidget);
      expect(find.text('DELETE_LOCAL'), findsNWidgets(2));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    });
  });
}
