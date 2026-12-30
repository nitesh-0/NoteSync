import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:localvault/core/constants.dart';
import 'package:localvault/core/storage/app_database.dart';
import 'package:localvault/core/storage/blob_storage.dart';
import 'package:path/path.dart' as p;

void main() {
  group('AppDatabase & VaultDao', () {
    late AppDatabase db;
    late VaultDao dao;

    setUp(() async {
      db = AppDatabase.inMemory();
      dao = db.vaultDao;
    });

    tearDown(() async {
      await db.close();
    });

    test('creates nested folders and renames without breaking child parent_id',
        () async {
      final rootFolder = await dao.createFolder(name: 'Projects');
      final childFolder = await dao.createFolder(
        name: 'LocalVault',
        parentId: rootFolder.id,
      );
      final note = await dao.createNote(
        name: 'Architecture.md',
        parentId: childFolder.id,
      );

      expect(rootFolder.version, 1);
      expect(childFolder.parentId, rootFolder.id);
      expect(note.parentId, childFolder.id);

      final renamedRoot = await dao.renameItem(rootFolder.id, 'Work Projects');
      expect(renamedRoot.id, rootFolder.id);
      expect(renamedRoot.name, 'Work Projects');
      expect(renamedRoot.version, 2);

      final renamedChild = await dao.renameItem(childFolder.id, 'Vault App');
      expect(renamedChild.id, childFolder.id);
      expect(renamedChild.parentId, rootFolder.id);
      expect(renamedChild.version, 2);

      final rootChildren = await dao.getChildren(rootFolder.id);
      expect(rootChildren.map((e) => e.id).toList(), [childFolder.id]);

      final childChildren = await dao.getChildren(childFolder.id);
      expect(childChildren.map((e) => e.id).toList(), [note.id]);
      expect(childChildren.first.parentId, childFolder.id);
    });

    test('prevents self-move and moving a folder into its descendant', () async {
      final a = await dao.createFolder(name: 'A');
      final b = await dao.createFolder(name: 'B', parentId: a.id);
      final c = await dao.createFolder(name: 'C', parentId: b.id);

      await expectLater(
        () => dao.moveItem(a.id, a.id),
        throwsA(isA<InvalidVaultOperationException>()),
      );
      await expectLater(
        () => dao.moveItem(a.id, b.id),
        throwsA(isA<InvalidVaultOperationException>()),
      );
      await expectLater(
        () => dao.moveItem(a.id, c.id),
        throwsA(isA<InvalidVaultOperationException>()),
      );

      final movedC = await dao.moveItem(c.id, null);
      expect(movedC.parentId, isNull);
      expect(movedC.version, 2);
    });

    test('excludes soft-deleted items from getChildren', () async {
      final folder = await dao.createFolder(name: 'Root');
      final kept = await dao.createNote(name: 'Keep.md', parentId: folder.id);
      final deleted =
          await dao.createNote(name: 'Gone.md', parentId: folder.id);

      await (db.update(db.items)..where((t) => t.id.equals(deleted.id))).write(
        const ItemsCompanion(isDeleted: Value(1)),
      );

      final visible = await dao.getChildren(folder.id);
      expect(visible.map((e) => e.id).toList(), [kept.id]);

      final all = await dao.getChildren(folder.id, includeDeleted: true);
      expect(all.length, 2);
    });

    test('updates note blob metadata and increments version', () async {
      final note = await dao.createNote(name: 'Todo.md');
      final fakeHash = sha256.convert(utf8.encode('hello')).toString();

      final updated = await dao.updateItemBlob(
        id: note.id,
        blobHash: fakeHash,
        sizeBytes: 5,
      );

      expect(updated.blobHash, fakeHash);
      expect(updated.sizeBytes, 5);
      expect(updated.version, 2);
      expect(await dao.getAllActiveBlobHashes(), {fakeHash});
    });

    test('initializes app_settings once without overwriting device_id',
        () async {
      await dao.ensureInitialized(defaultRole: DeviceRole.laptop);
      final id1 = await dao.getSetting(SettingKey.deviceId);
      final role1 = await dao.getSetting(SettingKey.deviceRole);
      final sync1 = await dao.getSetting(SettingKey.syncEnabled);

      expect(id1, isNotNull);
      expect(id1!.isNotEmpty, isTrue);
      expect(role1, DeviceRole.laptop);
      expect(sync1, 'true');

      await dao.setSyncEnabled(false);
      await dao.ensureInitialized(defaultRole: DeviceRole.phone);

      expect(await dao.getSetting(SettingKey.deviceId), id1);
      expect(await dao.getSetting(SettingKey.deviceRole), DeviceRole.laptop);
      expect(await dao.isSyncEnabled(), isFalse);
    });
  });

  group('BlobStorage', () {
    late Directory tempRoot;
    late BlobStorage storage;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('localvault_blob_test_');
      storage = BlobStorage(rootDir: tempRoot);
      await storage.init();
    });

    tearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test('writeBytes writes atomically and deduplicates identical content',
        () async {
      final payload = Uint8List.fromList(utf8.encode('LocalVault note body'));
      final expectedHash = sha256.convert(payload).toString();

      final res1 = await storage.writeBytes(payload);
      final res2 = await storage.writeBytes(payload);

      expect(res1.hash, expectedHash);
      expect(res1.sizeBytes, payload.length);
      expect(res2.hash, expectedHash);
      expect(res2.sizeBytes, payload.length);

      expect(await storage.readBlob(expectedHash), payload);

      final blobFiles = await storage.blobsDir.list().toList();
      expect(blobFiles.length, 1);

      final stagingFiles = await storage.stagingDir.list().toList();
      expect(stagingFiles, isEmpty);
    });

    test('writeStream computes matching SHA-256 across multiple chunks',
        () async {
      final chunks = [
        utf8.encode('chunk-1-'),
        utf8.encode('chunk-2-'),
        utf8.encode('chunk-3'),
      ];
      final combined = chunks.expand((c) => c).toList();
      final expectedHash = sha256.convert(combined).toString();

      final result = await storage.writeStream(Stream.fromIterable(chunks));

      expect(result.hash, expectedHash);
      expect(result.sizeBytes, combined.length);
      expect(await storage.readBlobText(expectedHash), 'chunk-1-chunk-2-chunk-3');
    });

    test('writeStream rejects oversized payload and deletes staging part',
        () async {
      await expectLater(
        () => storage.writeStream(
          Stream.fromIterable([List<int>.filled(64, 1), List<int>.filled(64, 2)]),
          maxBytes: 100,
        ),
        throwsA(isA<BlobTooLargeException>()),
      );

      final stagingFiles = await storage.stagingDir.list().toList();
      expect(stagingFiles, isEmpty);
      final blobFiles = await storage.blobsDir.list().toList();
      expect(blobFiles, isEmpty);
    });

    test('verifyAndPromotePart promotes matching hash and rejects mismatch',
        () async {
      final data = utf8.encode('verified content');
      final validHash = sha256.convert(data).toString();

      final validPart = storage.createStagingFile();
      await validPart.writeAsBytes(data, flush: true);
      final promoted = await storage.verifyAndPromotePart(validPart, validHash);
      expect(promoted.hash, validHash);
      expect(await validPart.exists(), isFalse);
      expect(await storage.blobExists(validHash), isTrue);

      final corruptPart = storage.createStagingFile();
      await corruptPart.writeAsBytes(utf8.encode('tampered!'), flush: true);
      final wrongHash = sha256.convert(utf8.encode('expected')).toString();

      await expectLater(
        () => storage.verifyAndPromotePart(corruptPart, wrongHash),
        throwsA(isA<BlobHashMismatchException>()),
      );
      expect(await corruptPart.exists(), isFalse);
      expect(await storage.blobExists(wrongHash), isFalse);
    });

    test('rejects invalid / path-traversal hashes', () async {
      for (final bad in [
        '../../etc/passwd',
        '../metadata.sqlite',
        'ABCDEF${'0' * 58}',
        'deadbeef',
        '',
      ]) {
        expect(
          () => storage.getBlobFile(bad),
          throwsA(isA<InvalidBlobHashException>()),
        );
      }
    });

    test('verifyAndPromotePart rejects files outside staging directory',
        () async {
      final outside = File(p.join(tempRoot.path, 'outside.part'));
      await outside.writeAsBytes(utf8.encode('x'));
      final validHash = sha256.convert(utf8.encode('x')).toString();

      await expectLater(
        () => storage.verifyAndPromotePart(outside, validHash),
        throwsA(isA<ArgumentError>()),
      );
      expect(await outside.exists(), isTrue);
    });

    test('garbageCollectUnreferencedBlobs removes only unreferenced files',
        () async {
      final keep = await storage.writeBytes(Uint8List.fromList(utf8.encode('keep')));
      final drop = await storage.writeBytes(Uint8List.fromList(utf8.encode('drop')));

      final removed = await storage.garbageCollectUnreferencedBlobs({keep.hash});
      expect(removed, 1);
      expect(await storage.blobExists(keep.hash), isTrue);
      expect(await storage.blobExists(drop.hash), isFalse);
    });

    test('init cleans stale .part files left in staging', () async {
      final stale = File(p.join(storage.stagingDir.path, 'stale-123.part'));
      await stale.writeAsString('partial');
      final removed = await storage.init();

      expect(removed, 1);
      expect(await stale.exists(), isFalse);
    });
  });
}
