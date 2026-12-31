import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localvault/core/constants.dart';
import 'package:localvault/core/security/tls_manager.dart';
import 'package:localvault/core/storage/app_database.dart';
import 'package:localvault/core/storage/blob_storage.dart';
import 'package:localvault/features/delete_flow/delete_flow_service.dart';
import 'package:localvault/features/pairing/pairing_service.dart';
import 'package:localvault/features/sync/laptop_server.dart';
import 'package:localvault/features/sync/mdns_service.dart';
import 'package:localvault/features/sync/sync_client.dart';
import 'package:localvault/features/sync/sync_diff.dart';
import 'package:localvault/features/vault/vault_service.dart';

void main() {
  group('SyncDiff (pure Dart)', () {
    test('buildConflictCopyName preserves extension', () {
      final date = DateTime(2026, 12, 30);
      expect(
        buildConflictCopyName('Notes.md', date),
        'Notes (Phone Conflict 2026-12-30).md',
      );
      expect(
        buildConflictCopyName('Untitled', date),
        'Untitled (Phone Conflict 2026-12-30)',
      );
    });

    test('identifies uploads, downloads, and parent-before-child ordering', () {
      const folder = SyncItemDto(
        id: 'folder-1',
        type: ItemType.folder,
        name: 'Projects',
        sizeBytes: 0,
        syncScope: SyncScope.both,
        version: 1,
        lastSyncedVersion: 0,
        isDeleted: 0,
        updatedAt: 1,
      );
      const childNote = SyncItemDto(
        id: 'note-1',
        parentId: 'folder-1',
        type: ItemType.note,
        name: 'Spec.md',
        blobHash: 'aaa',
        sizeBytes: 10,
        syncScope: SyncScope.both,
        version: 1,
        lastSyncedVersion: 0,
        isDeleted: 0,
        updatedAt: 2,
      );
      const laptopOnly = SyncItemDto(
        id: 'note-2',
        type: ItemType.note,
        name: 'Laptop.md',
        blobHash: 'bbb',
        sizeBytes: 20,
        syncScope: SyncScope.both,
        version: 1,
        lastSyncedVersion: 0,
        isDeleted: 0,
        updatedAt: 3,
      );

      // Intentionally put child before folder in input.
      final diff = computeSyncDiff(
        phoneItems: [childNote, folder],
        laptopItems: [laptopOnly],
      );

      expect(diff.toUpload.map((e) => e.id).toList(), ['folder-1', 'note-1']);
      expect(diff.toDownload.map((e) => e.id).toList(), ['note-2']);
      expect(diff.conflictCopies, isEmpty);
    });

    test('converges identical offline edits without creating conflict copy', () {
      const shared = SyncItemDto(
        id: 'n1',
        type: ItemType.note,
        name: 'Same.md',
        blobHash: 'samehash',
        sizeBytes: 5,
        syncScope: SyncScope.both,
        version: 3,
        lastSyncedVersion: 1,
        isDeleted: 0,
        updatedAt: 10,
      );

      final diff = computeSyncDiff(
        phoneItems: [shared],
        laptopItems: [shared.copyWith(version: 4)],
      );

      expect(diff.conflictCopies, isEmpty);
      expect(diff.converged.map((e) => e.id), contains('n1'));
    });

    test('creates conflict copy on divergent simultaneous offline edits', () {
      const phone = SyncItemDto(
        id: 'n1',
        type: ItemType.note,
        name: 'Notes.md',
        blobHash: 'phonehash',
        sizeBytes: 12,
        syncScope: SyncScope.both,
        version: 2,
        lastSyncedVersion: 1,
        isDeleted: 0,
        updatedAt: 100,
      );
      const laptop = SyncItemDto(
        id: 'n1',
        type: ItemType.note,
        name: 'Notes.md',
        blobHash: 'laptophash',
        sizeBytes: 15,
        syncScope: SyncScope.both,
        version: 2,
        lastSyncedVersion: 1,
        isDeleted: 0,
        updatedAt: 90,
      );

      final diff = computeSyncDiff(
        phoneItems: [phone],
        laptopItems: [laptop],
        now: DateTime(2026, 12, 30),
        idGenerator: () => 'conflict-uuid',
      );

      expect(diff.toDownload.single.blobHash, 'laptophash');
      expect(diff.conflictCopies.single.id, 'conflict-uuid');
      expect(
        diff.conflictCopies.single.name,
        'Notes (Phone Conflict 2026-12-30).md',
      );
      expect(diff.conflictCopies.single.blobHash, 'phonehash');
    });

    test('excludes local-only and soft-deleted items from resurrection', () {
      const localOnly = SyncItemDto(
        id: 'x1',
        type: ItemType.note,
        name: 'Secret.md',
        blobHash: 'hhh',
        sizeBytes: 5,
        syncScope: SyncScope.phoneOnly,
        version: 5,
        lastSyncedVersion: 1,
        isDeleted: 0,
        updatedAt: 10,
      );
      const laptopDeleted = SyncItemDto(
        id: 'x1',
        type: ItemType.note,
        name: 'Secret.md',
        blobHash: 'hhh',
        sizeBytes: 5,
        syncScope: SyncScope.both,
        version: 2,
        lastSyncedVersion: 1,
        isDeleted: 1,
        updatedAt: 11,
      );

      final diff = computeSyncDiff(
        phoneItems: [localOnly],
        laptopItems: [laptopDeleted],
      );
      expect(diff.toUpload, isEmpty);
      expect(diff.toDownload, isEmpty);
      expect(diff.conflictCopies, isEmpty);
    });
  });

  group('MdnsService URI helper', () {
    test('prefers non-link-local IPv4 and strips IPv6 zone IDs', () {
      final uri = MdnsService.buildUriFromHostAddresses(
        ['fe80::1%wlan0', '192.168.1.55'],
        8080,
      );
      expect(uri.toString(), 'https://192.168.1.55:8080');

      final ipv6Only = MdnsService.buildUriFromHostAddresses(
        ['fe80::1%wlan0'],
        8080,
      );
      expect(ipv6Only?.scheme, 'https');
      expect(ipv6Only?.port, 8080);
      expect(ipv6Only?.host, 'fe80::1');
    });
  });

  group('Full Sync Engine Integration Tests (LaptopServer <-> SyncClient)', () {
    late Directory laptopDir;
    late Directory phoneDir;
    late BlobStorage laptopBlobs;
    late BlobStorage phoneBlobs;
    late AppDatabase laptopDb;
    late AppDatabase phoneDb;
    late LaptopServer server;
    late SyncClient client;
    late Uri serverUri;
    late String sharedToken;
    late String certFingerprint;

    setUp(() async {
      laptopDir = await Directory.systemTemp.createTemp('lv_sync_laptop_');
      phoneDir = await Directory.systemTemp.createTemp('lv_sync_phone_');
      laptopBlobs = BlobStorage(rootDir: laptopDir);
      phoneBlobs = BlobStorage(rootDir: phoneDir);
      await laptopBlobs.init();
      await phoneBlobs.init();

      laptopDb = AppDatabase.inMemory();
      phoneDb = AppDatabase.inMemory();
      await laptopDb.vaultDao.ensureInitialized(defaultRole: DeviceRole.laptop);
      await phoneDb.vaultDao.ensureInitialized(defaultRole: DeviceRole.phone);

      server = LaptopServer(
        db: laptopDb,
        blobStorage: laptopBlobs,
        port: 0,
        loopbackPort: 0,
        bindAddress: InternetAddress.loopbackIPv4,
      );
      await server.start(startLoopback: false);

      serverUri = Uri(scheme: 'https', host: '127.0.0.1', port: server.boundPort!);
      final pairing = PairingService(db: laptopDb, blobStorage: laptopBlobs);
      final payload = await pairing.getOrCreateLaptopPairingPayload(
        ip: '127.0.0.1',
        port: server.boundPort!,
      );
      sharedToken = payload.token;
      certFingerprint = payload.certFingerprint;

      // Save pairing config on phone side.
      final phonePairing = PairingService(db: phoneDb, blobStorage: phoneBlobs);
      final probe = await phonePairing.pairAndVerifyLaptop(payload);
      expect(probe.reachable, isTrue);

      client = SyncClient(db: phoneDb, blobStorage: phoneBlobs);
    });

    tearDown(() async {
      await server.stop();
      await laptopDb.close();
      await phoneDb.close();
      if (await laptopDir.exists()) await laptopDir.delete(recursive: true);
      if (await phoneDir.exists()) await phoneDir.delete(recursive: true);
    });

    test('two-way sync transfers nested folders, notes, and binary files',
        () async {
      // Create nested folder + note on phone.
      final pFolder = await phoneDb.vaultDao.createFolder(name: 'Travel');
      final pBlob = await phoneBlobs.writeBytes(
        Uint8List.fromList(utf8.encode('Kyoto itinerary')),
      );
      final pNote = await phoneDb.vaultDao.createNote(
        name: 'Japan.md',
        parentId: pFolder.id,
        blobHash: pBlob.hash,
        sizeBytes: pBlob.sizeBytes,
      );

      // Create binary file on laptop.
      final lBytes = Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8]);
      final lBlob = await laptopBlobs.writeBytes(lBytes);
      final lFile = await laptopDb.vaultDao.createFile(
        name: 'ticket.bin',
        blobHash: lBlob.hash,
        sizeBytes: lBlob.sizeBytes,
        mimeType: 'application/octet-stream',
      );

      final result = await client.syncNow(
        targetUriOverride: serverUri,
        skipMdns: true,
      );

      expect(result.ok, isTrue, reason: result.message);
      expect(result.uploadedBlobs, 1);
      expect(result.downloadedBlobs, 1);

      // Verify laptop received phone's folder + note + blob.
      final laptopFolder = await laptopDb.vaultDao.getItemById(pFolder.id);
      final laptopNote = await laptopDb.vaultDao.getItemById(pNote.id);
      expect(laptopFolder?.name, 'Travel');
      expect(laptopNote?.parentId, pFolder.id);
      expect(await laptopBlobs.readBlobText(pBlob.hash), 'Kyoto itinerary');
      expect(laptopNote?.lastSyncedVersion, laptopNote?.version);

      // Verify phone received laptop's file + blob.
      final phoneFile = await phoneDb.vaultDao.getItemById(lFile.id);
      expect(phoneFile?.name, 'ticket.bin');
      expect(await phoneBlobs.readBlob(lBlob.hash), lBytes);
      expect(phoneFile?.lastSyncedVersion, phoneFile?.version);
    });

    test('offline "Delete from Laptop Only" + edit on phone produces NO re-sync loop',
        () async {
      // Initial sync of shared note.
      final blob1 = await phoneBlobs.writeBytes(
        Uint8List.fromList(utf8.encode('v1 shared')),
      );
      final note = await phoneDb.vaultDao.createNote(
        name: 'Private.md',
        blobHash: blob1.hash,
        sizeBytes: blob1.sizeBytes,
      );
      expect(
        (await client.syncNow(targetUriOverride: serverUri, skipMdns: true)).ok,
        isTrue,
      );
      expect(
        (await laptopDb.vaultDao.getItemById(note.id))?.isDeleted,
        0,
      );

      // Phone chooses Option 2: Delete from Laptop, Keep on Phone.
      final phoneDelete = DeleteFlowService(db: phoneDb);
      await phoneDelete.executeDelete(
        itemId: note.id,
        mode: DeleteMode.deleteOnOtherOnly,
      );

      // Phone edits the kept copy offline.
      final blob2 = await phoneBlobs.writeBytes(
        Uint8List.fromList(utf8.encode('v2 phone only edit')),
      );
      await phoneDb.vaultDao.updateItemBlob(
        id: note.id,
        blobHash: blob2.hash,
        sizeBytes: blob2.sizeBytes,
      );

      // Sync twice to verify NO re-sync loop or resurrection.
      final s1 = await client.syncNow(
        targetUriOverride: serverUri,
        skipMdns: true,
      );
      expect(s1.ok, isTrue, reason: s1.message);

      final s2 = await client.syncNow(
        targetUriOverride: serverUri,
        skipMdns: true,
      );
      expect(s2.ok, isTrue, reason: s2.message);

      final onLaptop = await laptopDb.vaultDao.getItemById(note.id);
      expect(onLaptop?.isDeleted, 1);

      final onPhone = await phoneDb.vaultDao.getItemById(note.id);
      expect(onPhone?.isDeleted, 0);
      expect(onPhone?.syncScope, SyncScope.phoneOnly);
      expect(await phoneBlobs.readBlobText(onPhone!.blobHash!), 'v2 phone only edit');

      final phoneCmds = await phoneDelete.getAllCommands();
      expect(phoneCmds.single.status, CommandStatus.acked);
    });

    test('simultaneous offline edit creates conflict copy preserving both contents',
        () async {
      final initial = await phoneBlobs.writeBytes(
        Uint8List.fromList(utf8.encode('base version')),
      );
      final note = await phoneDb.vaultDao.createNote(
        name: 'Meeting.md',
        blobHash: initial.hash,
        sizeBytes: initial.sizeBytes,
      );
      await client.syncNow(targetUriOverride: serverUri, skipMdns: true);

      // Both devices edit offline independently.
      final phoneEdit = await phoneBlobs.writeBytes(
        Uint8List.fromList(utf8.encode('phone offline edit')),
      );
      await phoneDb.vaultDao.updateItemBlob(
        id: note.id,
        blobHash: phoneEdit.hash,
        sizeBytes: phoneEdit.sizeBytes,
      );

      final laptopEdit = await laptopBlobs.writeBytes(
        Uint8List.fromList(utf8.encode('laptop offline edit')),
      );
      await laptopDb.vaultDao.updateItemBlob(
        id: note.id,
        blobHash: laptopEdit.hash,
        sizeBytes: laptopEdit.sizeBytes,
      );

      final res = await client.syncNow(
        targetUriOverride: serverUri,
        skipMdns: true,
      );
      expect(res.ok, isTrue, reason: res.message);
      expect(res.conflictCopiesCreated, 1);

      // Canonical item keeps laptop's edit on both devices.
      final pOrig = await phoneDb.vaultDao.getItemById(note.id);
      final lOrig = await laptopDb.vaultDao.getItemById(note.id);
      expect(await phoneBlobs.readBlobText(pOrig!.blobHash!), 'laptop offline edit');
      expect(await laptopBlobs.readBlobText(lOrig!.blobHash!), 'laptop offline edit');

      // Conflict copy preserves phone's edit on both devices.
      final pAll = await phoneDb.vaultDao.getAllItems();
      final lAll = await laptopDb.vaultDao.getAllItems();
      final pConflict = pAll.singleWhere(
        (e) => e.name.contains('(Phone Conflict '),
      );
      final lConflict = lAll.singleWhere(
        (e) => e.name.contains('(Phone Conflict '),
      );
      expect(pConflict.name, endsWith('.md'));
      expect(lConflict.name, pConflict.name);
      expect(await phoneBlobs.readBlobText(pConflict.blobHash!), 'phone offline edit');
      expect(await laptopBlobs.readBlobText(lConflict.blobHash!), 'phone offline edit');
    });

    test('Sync Toggle OFF returns 503 / paused without mutating state',
        () async {
      final blob = await phoneBlobs.writeBytes(
        Uint8List.fromList(utf8.encode('should not upload')),
      );
      final note = await phoneDb.vaultDao.createNote(
        name: 'Blocked.md',
        blobHash: blob.hash,
        sizeBytes: blob.sizeBytes,
      );

      await laptopDb.vaultDao.setSyncEnabled(false);

      final res = await client.syncNow(
        targetUriOverride: serverUri,
        skipMdns: true,
      );
      expect(res.outcome, SyncOutcome.paused);
      expect(res.message, contains('paused'));
      expect(await laptopDb.vaultDao.getItemById(note.id), isNull);
    });

    test('corrupted blob upload returns 400 and cleans staging part file',
        () async {
      final expectedHash = sha256.convert(utf8.encode('good bytes')).toString();
      final httpClient = TlsManager.createPinnedHttpClient(certFingerprint);
      try {
        final req = await httpClient.putUrl(
          serverUri.replace(path: '/blobs/$expectedHash'),
        );
        req.headers.set('Authorization', 'Bearer $sharedToken');
        req.add(utf8.encode('tampered bytes!'));
        final res = await req.close();
        expect(res.statusCode, 400);
        await res.drain<void>();
      } finally {
        httpClient.close(force: true);
      }

      expect(await laptopBlobs.blobExists(expectedHash), isFalse);
      final stagingEntries = await laptopBlobs.stagingDir.list().toList();
      expect(stagingEntries, isEmpty);
    });

    test('duplicate command retry is idempotent and always ACKs', () async {
      final note = await laptopDb.vaultDao.createNote(name: 'RetryTarget.md');
      final httpClient = TlsManager.createPinnedHttpClient(certFingerprint);
      try {
        for (var i = 0; i < 2; i++) {
          final req = await httpClient.postUrl(
            serverUri.replace(path: '/sync/commands'),
          );
          req.headers.set('Authorization', 'Bearer $sharedToken');
          req.headers.contentType = ContentType.json;
          req.add(utf8.encode(jsonEncode({
            'commands': [
              {
                'cmd_id': 'same-cmd-id',
                'action': CommandAction.deleteLocal,
                'item_id': note.id,
              },
            ],
            'acked_cmd_ids': <String>[],
          })));
          final res = await req.close();
          expect(res.statusCode, 200);
          final body = jsonDecode(await utf8.decodeStream(res)) as Map<String, dynamic>;
          expect(body['acked_cmd_ids'], ['same-cmd-id']);
        }
      } finally {
        httpClient.close(force: true);
      }

      final after = await laptopDb.vaultDao.getItemById(note.id);
      expect(after?.isDeleted, 1);
      // Version bumped only once despite two identical command deliveries.
      expect(after?.version, 2);
    });

    test('fresh Laptop and Phone share canonical Home ID and sync edits both ways with zero conflict copies',
        () async {
      final laptopVault = VaultService(
        dao: laptopDb.vaultDao,
        blobStorage: laptopBlobs,
      );
      final phoneVault = VaultService(
        dao: phoneDb.vaultDao,
        blobStorage: phoneBlobs,
      );

      final laptopHome = await laptopVault.ensureHomePage();
      final phoneHome = await phoneVault.ensureHomePage();

      expect(laptopHome.id, kCanonicalHomePageId);
      expect(phoneHome.id, kCanonicalHomePageId);
      expect(laptopHome.lastSyncedVersion, 1);
      expect(phoneHome.lastSyncedVersion, 1);

      // User writes on Phone's Home page.
      await phoneVault.saveNoteContent(
        itemId: phoneHome.id,
        content: 'Hello from phone',
      );
      final s1 = await client.syncNow(
        targetUriOverride: serverUri,
        skipMdns: true,
      );
      expect(s1.ok, isTrue, reason: s1.message);
      expect(s1.conflictCopiesCreated, 0);

      final laptopAfterPhoneEdit =
          await laptopDb.vaultDao.getItemById(kCanonicalHomePageId);
      expect(
        await laptopBlobs.readBlobText(laptopAfterPhoneEdit!.blobHash!),
        'Hello from phone',
      );

      // User edits on Laptop's Home page.
      await laptopVault.saveNoteContent(
        itemId: laptopHome.id,
        content: 'Updated on laptop',
      );
      final s2 = await client.syncNow(
        targetUriOverride: serverUri,
        skipMdns: true,
      );
      expect(s2.ok, isTrue, reason: s2.message);
      expect(s2.conflictCopiesCreated, 0);

      final phoneAfterLaptopEdit =
          await phoneDb.vaultDao.getItemById(kCanonicalHomePageId);
      expect(
        await phoneBlobs.readBlobText(phoneAfterLaptopEdit!.blobHash!),
        'Updated on laptop',
      );

      // Exactly one Home page on each device.
      final laptopHomes = (await laptopDb.vaultDao.getAllItems())
          .where((e) => e.name == 'Home' && e.isDeleted == 0)
          .toList();
      final phoneHomes = (await phoneDb.vaultDao.getAllItems())
          .where((e) => e.name == 'Home' && e.isDeleted == 0)
          .toList();
      expect(laptopHomes, hasLength(1));
      expect(phoneHomes, hasLength(1));
    });
  });
}
