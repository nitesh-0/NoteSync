import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../constants.dart';

part 'app_database.g.dart';

@DataClassName('VaultItem')
class Items extends Table {
  TextColumn get id => text()();
  TextColumn get parentId => text().nullable()();
  TextColumn get type => text()();
  TextColumn get name => text()();
  TextColumn get mimeType => text().nullable()();
  TextColumn get blobHash => text().nullable()();
  IntColumn get sizeBytes => integer().withDefault(const Constant(0))();
  TextColumn get syncScope =>
      text().withDefault(const Constant(SyncScope.both))();
  IntColumn get version => integer().withDefault(const Constant(1))();
  IntColumn get lastSyncedVersion => integer().withDefault(const Constant(0))();
  IntColumn get isDeleted => integer().withDefault(const Constant(0))();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

@DataClassName('QueuedCommand')
class CommandQueue extends Table {
  TextColumn get cmdId => text()();
  TextColumn get action => text()();
  TextColumn get itemId => text()();
  TextColumn get targetDevice => text()();
  TextColumn get status =>
      text().withDefault(const Constant(CommandStatus.pending))();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {cmdId};
}

@DataClassName('PeerRecord')
class PeerConfig extends Table {
  TextColumn get peerDeviceId => text()();
  TextColumn get peerName => text()();
  TextColumn get sharedToken => text()();
  TextColumn get certFingerprint => text()();
  TextColumn get lastKnownIp => text().nullable()();
  IntColumn get port =>
      integer().withDefault(const Constant(AppConstants.defaultServerPort))();
  IntColumn get lastSyncAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {peerDeviceId};
}

@DataClassName('AppSetting')
class AppSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

/// Resolves the private LocalVault root directory:
/// `<getApplicationSupportDirectory()>/localvault/`
Future<Directory> resolveVaultRootDirectory() async {
  final supportDir = await getApplicationSupportDirectory();
  final vaultDir = Directory(p.join(supportDir.path, AppConstants.appFolderName));
  if (!await vaultDir.exists()) {
    await vaultDir.create(recursive: true);
  }
  return vaultDir;
}

@DriftDatabase(
  tables: [Items, CommandQueue, PeerConfig, AppSettings],
  daos: [VaultDao],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
      : super(executor ?? _openDefaultConnection());

  AppDatabase.inMemory() : super(NativeDatabase.memory());

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_items_parent_deleted '
            'ON items (parent_id, is_deleted)',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_items_blob_hash '
            'ON items (blob_hash)',
          );
          await customStatement(
            'CREATE INDEX IF NOT EXISTS idx_command_queue_status_target '
            'ON command_queue (status, target_device)',
          );
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA busy_timeout = 5000');
          await customStatement('PRAGMA foreign_keys = ON');
          // WAL mode allows concurrent readers alongside a single writer
          // (UI + background/local HTTP server). Ignored on in-memory DBs.
          await customStatement('PRAGMA journal_mode = WAL');
        },
      );

  static QueryExecutor _openDefaultConnection() {
    return driftDatabase(
      name: 'metadata',
      native: DriftNativeOptions(
        shareAcrossIsolates: true,
        databasePath: () async {
          final vaultDir = await resolveVaultRootDirectory();
          return p.join(vaultDir.path, AppConstants.databaseFileName);
        },
      ),
    );
  }
}

class InvalidVaultOperationException implements Exception {
  final String message;
  InvalidVaultOperationException(this.message);

  @override
  String toString() => 'InvalidVaultOperationException: $message';
}

@DriftAccessor(tables: [Items, CommandQueue, PeerConfig, AppSettings])
class VaultDao extends DatabaseAccessor<AppDatabase> with _$VaultDaoMixin {
  final Uuid _uuid;

  VaultDao(super.db, {Uuid? uuid}) : _uuid = uuid ?? const Uuid();

  int _nowMs() => DateTime.now().millisecondsSinceEpoch;

  String _normalizeName(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw InvalidVaultOperationException('Item name cannot be empty.');
    }
    return trimmed;
  }

  void _validateSyncScope(String scope) {
    if (!SyncScope.all.contains(scope)) {
      throw InvalidVaultOperationException('Invalid sync_scope "$scope".');
    }
  }

  Future<void> _assertValidParent(String? parentId) async {
    if (parentId == null) return;
    final parent = await getItemById(parentId);
    if (parent == null || parent.isDeleted == 1) {
      throw InvalidVaultOperationException(
        'Parent "$parentId" does not exist or is deleted.',
      );
    }
    if (parent.type != ItemType.folder && parent.type != ItemType.note) {
      throw InvalidVaultOperationException(
        'Parent item "$parentId" cannot contain nested items.',
      );
    }
  }

  // ---------------------------------------------------------------------------
  // App Settings & First-Launch Initialization
  // ---------------------------------------------------------------------------

  Future<String?> getSetting(String key) async {
    final row = await (select(appSettings)..where((t) => t.key.equals(key)))
        .getSingleOrNull();
    return row?.value;
  }

  Future<void> setSetting(String key, String value) async {
    await into(appSettings).insertOnConflictUpdate(
      AppSettingsCompanion.insert(key: key, value: value),
    );
  }

  /// Ensures `device_id`, `device_role`, and `sync_enabled` exist on first
  /// launch without overwriting existing values on subsequent launches.
  Future<void> ensureInitialized({String? defaultRole}) async {
    final role = defaultRole ??
        (Platform.isLinux ? DeviceRole.laptop : DeviceRole.phone);
    if (!DeviceRole.all.contains(role)) {
      throw InvalidVaultOperationException('Invalid device_role "$role".');
    }

    await transaction(() async {
      final existingId = await getSetting(SettingKey.deviceId);
      if (existingId == null || existingId.isEmpty) {
        await setSetting(SettingKey.deviceId, _uuid.v4());
      }

      final existingRole = await getSetting(SettingKey.deviceRole);
      if (existingRole == null || existingRole.isEmpty) {
        await setSetting(SettingKey.deviceRole, role);
      }

      final existingSync = await getSetting(SettingKey.syncEnabled);
      if (existingSync == null || existingSync.isEmpty) {
        await setSetting(SettingKey.syncEnabled, 'true');
      }
    });
  }

  Future<String> getDeviceId() async {
    await ensureInitialized();
    return (await getSetting(SettingKey.deviceId))!;
  }

  Future<String> getDeviceRole() async {
    await ensureInitialized();
    return (await getSetting(SettingKey.deviceRole))!;
  }

  Future<bool> isSyncEnabled() async {
    final value = await getSetting(SettingKey.syncEnabled);
    return (value ?? 'true') == 'true';
  }

  Future<void> setSyncEnabled(bool enabled) async {
    await setSetting(SettingKey.syncEnabled, enabled ? 'true' : 'false');
  }

  Stream<bool> watchSyncEnabled() {
    return (select(appSettings)
          ..where((t) => t.key.equals(SettingKey.syncEnabled)))
        .watchSingleOrNull()
        .map((row) => (row?.value ?? 'true') == 'true');
  }

  // ---------------------------------------------------------------------------
  // Item CRUD (auto-incrementing version on every mutation)
  // ---------------------------------------------------------------------------

  Future<VaultItem> createFolder({
    required String name,
    String? parentId,
    String syncScope = SyncScope.both,
  }) async {
    final cleanName = _normalizeName(name);
    _validateSyncScope(syncScope);

    return transaction(() async {
      await _assertValidParent(parentId);
      final id = _uuid.v4();
      final now = _nowMs();
      final companion = ItemsCompanion.insert(
        id: id,
        parentId: Value(parentId),
        type: ItemType.folder,
        name: cleanName,
        syncScope: Value(syncScope),
        version: const Value(1),
        lastSyncedVersion: const Value(0),
        isDeleted: const Value(0),
        updatedAt: now,
      );
      await into(items).insert(companion);
      return (await getItemById(id))!;
    });
  }

  Future<VaultItem> createNote({
    required String name,
    String? idOverride,
    String? parentId,
    String? blobHash,
    int sizeBytes = 0,
    String mimeType = 'text/markdown',
    String syncScope = SyncScope.both,
    int lastSyncedVersion = 0,
  }) async {
    final cleanName = _normalizeName(name);
    _validateSyncScope(syncScope);

    return transaction(() async {
      await _assertValidParent(parentId);
      final id = idOverride ?? _uuid.v4();
      final now = _nowMs();
      final companion = ItemsCompanion.insert(
        id: id,
        parentId: Value(parentId),
        type: ItemType.note,
        name: cleanName,
        mimeType: Value(mimeType),
        blobHash: Value(blobHash),
        sizeBytes: Value(sizeBytes),
        syncScope: Value(syncScope),
        version: const Value(1),
        lastSyncedVersion: Value(lastSyncedVersion),
        isDeleted: const Value(0),
        updatedAt: now,
      );
      await into(items).insert(companion);
      return (await getItemById(id))!;
    });
  }

  Future<VaultItem> createFile({
    required String name,
    required String blobHash,
    required int sizeBytes,
    String? parentId,
    String? mimeType,
    String syncScope = SyncScope.both,
  }) async {
    final cleanName = _normalizeName(name);
    _validateSyncScope(syncScope);

    return transaction(() async {
      await _assertValidParent(parentId);
      final id = _uuid.v4();
      final now = _nowMs();
      final companion = ItemsCompanion.insert(
        id: id,
        parentId: Value(parentId),
        type: ItemType.file,
        name: cleanName,
        mimeType: Value(mimeType),
        blobHash: Value(blobHash),
        sizeBytes: Value(sizeBytes),
        syncScope: Value(syncScope),
        version: const Value(1),
        lastSyncedVersion: const Value(0),
        isDeleted: const Value(0),
        updatedAt: now,
      );
      await into(items).insert(companion);
      return (await getItemById(id))!;
    });
  }

  Future<VaultItem?> getItemById(String id) {
    return (select(items)..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  Future<List<VaultItem>> getChildren(
    String? parentId, {
    bool includeDeleted = false,
  }) async {
    final query = select(items)
      ..where((t) {
        final parentMatch = parentId == null
            ? t.parentId.isNull()
            : t.parentId.equals(parentId);
        if (includeDeleted) return parentMatch;
        return parentMatch & t.isDeleted.equals(0);
      });
    final results = await query.get();
    return _sortItems(results);
  }

  Stream<List<VaultItem>> watchChildren(
    String? parentId, {
    bool includeDeleted = false,
  }) {
    final query = select(items)
      ..where((t) {
        final parentMatch = parentId == null
            ? t.parentId.isNull()
            : t.parentId.equals(parentId);
        if (includeDeleted) return parentMatch;
        return parentMatch & t.isDeleted.equals(0);
      });
    return query.watch().map(_sortItems);
  }

  Future<List<VaultItem>> getAllItems({bool includeDeleted = false}) async {
    final query = select(items);
    if (!includeDeleted) {
      query.where((t) => t.isDeleted.equals(0));
    }
    return query.get();
  }

  Future<Set<String>> getAllActiveBlobHashes() async {
    final rows = await (select(items)
          ..where((t) => t.isDeleted.equals(0) & t.blobHash.isNotNull()))
        .get();
    return rows.map((r) => r.blobHash!).toSet();
  }

  Future<VaultItem> renameItem(String id, String newName) async {
    final cleanName = _normalizeName(newName);
    return transaction(() async {
      final existing = await getItemById(id);
      if (existing == null || existing.isDeleted == 1) {
        throw InvalidVaultOperationException('Item "$id" not found.');
      }
      await (update(items)..where((t) => t.id.equals(id))).write(
        ItemsCompanion(
          name: Value(cleanName),
          version: Value(existing.version + 1),
          updatedAt: Value(_nowMs()),
        ),
      );
      return (await getItemById(id))!;
    });
  }

  Future<VaultItem> updateItemBlob({
    required String id,
    required String blobHash,
    required int sizeBytes,
    String? mimeType,
  }) async {
    return transaction(() async {
      final existing = await getItemById(id);
      if (existing == null || existing.isDeleted == 1) {
        throw InvalidVaultOperationException('Item "$id" not found.');
      }
      if (existing.type == ItemType.folder) {
        throw InvalidVaultOperationException(
          'Cannot attach a blob to a folder.',
        );
      }
      await (update(items)..where((t) => t.id.equals(id))).write(
        ItemsCompanion(
          blobHash: Value(blobHash),
          sizeBytes: Value(sizeBytes),
          mimeType: mimeType != null ? Value(mimeType) : const Value.absent(),
          version: Value(existing.version + 1),
          updatedAt: Value(_nowMs()),
        ),
      );
      return (await getItemById(id))!;
    });
  }

  /// Moves [id] under [newParentId] (null for root), rejecting self-moves and
  /// cycles where [newParentId] is a descendant of [id].
  Future<VaultItem> moveItem(String id, String? newParentId) async {
    return transaction(() async {
      final existing = await getItemById(id);
      if (existing == null || existing.isDeleted == 1) {
        throw InvalidVaultOperationException('Item "$id" not found.');
      }
      if (newParentId == id) {
        throw InvalidVaultOperationException(
          'Cannot move an item into itself.',
        );
      }
      await _assertValidParent(newParentId);

      if (newParentId != null &&
          (existing.type == ItemType.folder ||
              existing.type == ItemType.note)) {
        final subtree = await getSubtreeIds(id, includeDeleted: true);
        if (subtree.contains(newParentId)) {
          throw InvalidVaultOperationException(
            'Cannot move an item into one of its own nested pages.',
          );
        }
      }

      await (update(items)..where((t) => t.id.equals(id))).write(
        ItemsCompanion(
          parentId: Value(newParentId),
          version: Value(existing.version + 1),
          updatedAt: Value(_nowMs()),
        ),
      );
      return (await getItemById(id))!;
    });
  }

  /// Returns [rootId] followed by all descendant item IDs using cycle-safe BFS.
  Future<List<String>> getSubtreeIds(
    String rootId, {
    bool includeDeleted = true,
  }) async {
    final allRows = await getAllItems(includeDeleted: includeDeleted);
    final childrenByParent = <String, List<String>>{};
    for (final item in allRows) {
      final parentId = item.parentId;
      if (parentId != null) {
        childrenByParent.putIfAbsent(parentId, () => []).add(item.id);
      }
    }

    final visited = <String>{};
    final result = <String>[];
    final queue = <String>[rootId];

    while (queue.isNotEmpty) {
      final current = queue.removeAt(0);
      if (!visited.add(current)) continue;
      result.add(current);
      final kids = childrenByParent[current];
      if (kids != null) {
        queue.addAll(kids);
      }
    }
    return result;
  }

  List<VaultItem> _sortItems(List<VaultItem> list) {
    final sorted = List<VaultItem>.from(list);
    sorted.sort((a, b) {
      final aIsFolder = a.type == ItemType.folder;
      final bIsFolder = b.type == ItemType.folder;
      if (aIsFolder != bIsFolder) {
        return aIsFolder ? -1 : 1;
      }
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return sorted;
  }
}
