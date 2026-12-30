import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants.dart';
import '../../core/storage/app_database.dart';

enum DeleteMode {
  /// Option 1: Delete here locally, tell the other device to keep it as local-only.
  deleteHereOnly,

  /// Option 2: Keep here as local-only, tell the other device to delete it.
  deleteOnOtherOnly,

  /// Option 3: Delete here locally, tell the other device to delete it too.
  deleteOnBoth,
}

class DeleteFlowResult {
  final DeleteMode mode;
  final List<String> affectedItemIds;
  final List<String> enqueuedCommandIds;
  final bool deletedLocally;

  const DeleteFlowResult({
    required this.mode,
    required this.affectedItemIds,
    required this.enqueuedCommandIds,
    required this.deletedLocally,
  });
}

/// Handles asymmetric 3-way deletes, recursive folder cascades, scope
/// transitions, re-enabling sync, and persistent `command_queue` entries.
class DeleteFlowService {
  final AppDatabase db;
  final Uuid _uuid;

  DeleteFlowService({
    required this.db,
    Uuid? uuid,
  }) : _uuid = uuid ?? const Uuid();

  int _nowMs() => DateTime.now().millisecondsSinceEpoch;

  String _scopeForDevice(String deviceRole) {
    return deviceRole == DeviceRole.laptop
        ? SyncScope.laptopOnly
        : SyncScope.phoneOnly;
  }

  /// Executes a 3-way delete for [itemId] (and all non-deleted descendants if
  /// it is a folder) inside a single SQLite transaction.
  Future<DeleteFlowResult> executeDelete({
    required String itemId,
    required DeleteMode mode,
    String? currentDeviceRoleOverride,
  }) async {
    final role = currentDeviceRoleOverride ?? await db.vaultDao.getDeviceRole();
    if (!DeviceRole.all.contains(role)) {
      throw InvalidVaultOperationException('Invalid device_role "$role".');
    }
    final otherDevice = DeviceRole.opposite(role);
    final localOnlyScope = _scopeForDevice(role);
    final otherOnlyScope = _scopeForDevice(otherDevice);

    return db.transaction(() async {
      final root = await db.vaultDao.getItemById(itemId);
      if (root == null || root.isDeleted == 1) {
        throw InvalidVaultOperationException(
          'Item "$itemId" does not exist or is already deleted.',
        );
      }

      final targetIds = (root.type == ItemType.folder || root.type == ItemType.note)
          ? await db.vaultDao.getSubtreeIds(itemId, includeDeleted: false)
          : <String>[itemId];

      final now = _nowMs();
      final cmdIds = <String>[];

      for (final id in targetIds) {
        final existing = await db.vaultDao.getItemById(id);
        if (existing == null || existing.isDeleted == 1) continue;

        // Replace any superseded pending command for the same item & target.
        await (db.delete(db.commandQueue)
              ..where((t) =>
                  t.itemId.equals(id) &
                  t.targetDevice.equals(otherDevice) &
                  t.status.equals(CommandStatus.pending)))
            .go();

        final cmdId = _uuid.v4();
        switch (mode) {
          case DeleteMode.deleteHereOnly:
            await (db.update(db.items)..where((t) => t.id.equals(id))).write(
              ItemsCompanion(
                isDeleted: const Value(1),
                syncScope: Value(otherOnlyScope),
                version: Value(existing.version + 1),
                updatedAt: Value(now),
              ),
            );
            await db.into(db.commandQueue).insert(
                  CommandQueueCompanion.insert(
                    cmdId: cmdId,
                    action: CommandAction.setScopeLocalOnly,
                    itemId: id,
                    targetDevice: otherDevice,
                    status: const Value(CommandStatus.pending),
                    createdAt: now,
                  ),
                );
            cmdIds.add(cmdId);

          case DeleteMode.deleteOnOtherOnly:
            await (db.update(db.items)..where((t) => t.id.equals(id))).write(
              ItemsCompanion(
                syncScope: Value(localOnlyScope),
                version: Value(existing.version + 1),
                updatedAt: Value(now),
              ),
            );
            await db.into(db.commandQueue).insert(
                  CommandQueueCompanion.insert(
                    cmdId: cmdId,
                    action: CommandAction.deleteLocal,
                    itemId: id,
                    targetDevice: otherDevice,
                    status: const Value(CommandStatus.pending),
                    createdAt: now,
                  ),
                );
            cmdIds.add(cmdId);

          case DeleteMode.deleteOnBoth:
            await (db.update(db.items)..where((t) => t.id.equals(id))).write(
              ItemsCompanion(
                isDeleted: const Value(1),
                version: Value(existing.version + 1),
                updatedAt: Value(now),
              ),
            );
            await db.into(db.commandQueue).insert(
                  CommandQueueCompanion.insert(
                    cmdId: cmdId,
                    action: CommandAction.deleteLocal,
                    itemId: id,
                    targetDevice: otherDevice,
                    status: const Value(CommandStatus.pending),
                    createdAt: now,
                  ),
                );
            cmdIds.add(cmdId);
        }
      }

      return DeleteFlowResult(
        mode: mode,
        affectedItemIds: targetIds,
        enqueuedCommandIds: cmdIds,
        deletedLocally: mode != DeleteMode.deleteOnOtherOnly,
      );
    });
  }

  /// Resets `sync_scope` back to `'both'` and increments `version` for [itemId]
  /// (and non-deleted descendants if it is a folder). Also cancels any unsent
  /// `pending` `DELETE_LOCAL` command targeting the other device so re-enabling
  /// sync cannot immediately wipe the peer's copy.
  Future<List<String>> reEnableSync(
    String itemId, {
    String? currentDeviceRoleOverride,
  }) async {
    final role = currentDeviceRoleOverride ?? await db.vaultDao.getDeviceRole();
    final otherDevice = DeviceRole.opposite(role);

    return db.transaction(() async {
      final root = await db.vaultDao.getItemById(itemId);
      if (root == null || root.isDeleted == 1) {
        throw InvalidVaultOperationException(
          'Item "$itemId" does not exist or is deleted.',
        );
      }

      final targetIds = (root.type == ItemType.folder || root.type == ItemType.note)
          ? await db.vaultDao.getSubtreeIds(itemId, includeDeleted: false)
          : <String>[itemId];

      final now = _nowMs();
      final updatedIds = <String>[];

      for (final id in targetIds) {
        final existing = await db.vaultDao.getItemById(id);
        if (existing == null || existing.isDeleted == 1) continue;

        if (existing.syncScope != SyncScope.both) {
          await (db.update(db.items)..where((t) => t.id.equals(id))).write(
            ItemsCompanion(
              syncScope: const Value(SyncScope.both),
              version: Value(existing.version + 1),
              updatedAt: Value(now),
            ),
          );
          updatedIds.add(id);
        }

        // Cancel any unsent DELETE_LOCAL / SET_SCOPE_LOCAL_ONLY pending command.
        await (db.delete(db.commandQueue)
              ..where((t) =>
                  t.itemId.equals(id) &
                  t.targetDevice.equals(otherDevice) &
                  t.status.equals(CommandStatus.pending)))
            .go();
      }

      return updatedIds;
    });
  }

  /// Returns all queued commands ordered newest first.
  Future<List<QueuedCommand>> getAllCommands() {
    return (db.select(db.commandQueue)
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .get();
  }

  /// Reactive stream of all commands in `command_queue`, newest first.
  Stream<List<QueuedCommand>> watchAllCommands() {
    return (db.select(db.commandQueue)
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .watch();
  }

  /// Returns pending commands targeting [targetDevice], oldest first.
  Future<List<QueuedCommand>> getPendingCommandsFor(String targetDevice) {
    return (db.select(db.commandQueue)
          ..where((t) =>
              t.targetDevice.equals(targetDevice) &
              t.status.equals(CommandStatus.pending))
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
        .get();
  }

  /// Marks the specified command IDs as `acked`.
  Future<int> markCommandsAcked(Iterable<String> cmdIds) async {
    final ids = cmdIds.toList();
    if (ids.isEmpty) return 0;
    return (db.update(db.commandQueue)..where((t) => t.cmdId.isIn(ids))).write(
      const CommandQueueCompanion(status: Value(CommandStatus.acked)),
    );
  }
}
