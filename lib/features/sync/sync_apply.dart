import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart';
import 'package:shelf/shelf.dart';

import '../../core/constants.dart';
import '../../core/storage/app_database.dart';
import 'sync_diff.dart';

class PayloadTooLargeException implements Exception {
  final int maxBytes;
  PayloadTooLargeException(this.maxBytes);

  @override
  String toString() => 'PayloadTooLargeException: exceeded $maxBytes bytes.';
}

/// Reads a bounded HTTP body into bytes (prevents unbounded RAM consumption).
Future<Uint8List> readBoundedBytes(
  Request request, {
  int maxBytes = 8 * 1024 * 1024,
}) async {
  final builder = BytesBuilder(copy: false);
  var total = 0;
  await for (final chunk in request.read()) {
    total += chunk.length;
    if (total > maxBytes) {
      throw PayloadTooLargeException(maxBytes);
    }
    builder.add(chunk);
  }
  return builder.takeBytes();
}

Future<Map<String, dynamic>> readBoundedJsonMap(
  Request request, {
  int maxBytes = 8 * 1024 * 1024,
}) async {
  final bytes = await readBoundedBytes(request, maxBytes: maxBytes);
  if (bytes.isEmpty) return <String, dynamic>{};
  final decoded = jsonDecode(utf8.decode(bytes));
  if (decoded is! Map<String, dynamic>) {
    throw const FormatException('Expected a JSON object.');
  }
  return decoded;
}

/// Applies an incoming peer command (`DELETE_LOCAL` or `SET_SCOPE_LOCAL_ONLY`)
/// idempotently on [db] for [localDeviceRole]. Recursively traverses non-deleted
/// descendants when [itemId] is a folder.
Future<void> applyIncomingCommand({
  required AppDatabase db,
  required String action,
  required String itemId,
  required String localDeviceRole,
}) async {
  final localOnlyScope = localDeviceRole == DeviceRole.laptop
      ? SyncScope.laptopOnly
      : SyncScope.phoneOnly;
  final now = DateTime.now().millisecondsSinceEpoch;

  await db.transaction(() async {
    final root = await db.vaultDao.getItemById(itemId);
    if (root == null) return; // Idempotent no-op if already absent.

    final targetIds = (root.type == ItemType.folder || root.type == ItemType.note)
        ? await db.vaultDao.getSubtreeIds(itemId, includeDeleted: false)
        : <String>[itemId];

    for (final id in targetIds) {
      final existing = await db.vaultDao.getItemById(id);
      if (existing == null) continue;

      switch (action) {
        case CommandAction.deleteLocal:
          if (existing.isDeleted == 1) continue;
          await (db.update(db.items)..where((t) => t.id.equals(id))).write(
            ItemsCompanion(
              isDeleted: const Value(1),
              version: Value(existing.version + 1),
              updatedAt: Value(now),
            ),
          );
        case CommandAction.setScopeLocalOnly:
          if (existing.isDeleted == 1) continue;
          if (existing.syncScope == localOnlyScope) continue;
          await (db.update(db.items)..where((t) => t.id.equals(id))).write(
            ItemsCompanion(
              syncScope: Value(localOnlyScope),
              version: Value(existing.version + 1),
              updatedAt: Value(now),
            ),
          );
      }
    }
  });
}

/// Inserts or updates a synced item metadata row inside [db].
Future<void> upsertSyncedItem(
  AppDatabase db,
  SyncItemDto dto, {
  required int lastSyncedVersion,
}) async {
  await db.into(db.items).insertOnConflictUpdate(
        ItemsCompanion.insert(
          id: dto.id,
          parentId: Value(dto.parentId),
          type: dto.type,
          name: dto.name,
          mimeType: Value(dto.mimeType),
          blobHash: Value(dto.blobHash),
          sizeBytes: Value(dto.sizeBytes),
          syncScope: Value(dto.syncScope),
          version: Value(dto.version),
          lastSyncedVersion: Value(lastSyncedVersion),
          isDeleted: Value(dto.isDeleted),
          updatedAt: dto.updatedAt,
        ),
      );
}

/// Marks `last_synced_version = version` for [itemId] when its content blob
/// has been verified locally.
Future<void> commitItemSyncedVersion(
  AppDatabase db,
  String itemId,
  int version,
) async {
  await (db.update(db.items)..where((t) => t.id.equals(itemId))).write(
    ItemsCompanion(lastSyncedVersion: Value(version)),
  );
}
