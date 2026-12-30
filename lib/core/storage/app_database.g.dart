// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $ItemsTable extends Items with TableInfo<$ItemsTable, VaultItem> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ItemsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _parentIdMeta = const VerificationMeta(
    'parentId',
  );
  @override
  late final GeneratedColumn<String> parentId = GeneratedColumn<String>(
    'parent_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _typeMeta = const VerificationMeta('type');
  @override
  late final GeneratedColumn<String> type = GeneratedColumn<String>(
    'type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _mimeTypeMeta = const VerificationMeta(
    'mimeType',
  );
  @override
  late final GeneratedColumn<String> mimeType = GeneratedColumn<String>(
    'mime_type',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _blobHashMeta = const VerificationMeta(
    'blobHash',
  );
  @override
  late final GeneratedColumn<String> blobHash = GeneratedColumn<String>(
    'blob_hash',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sizeBytesMeta = const VerificationMeta(
    'sizeBytes',
  );
  @override
  late final GeneratedColumn<int> sizeBytes = GeneratedColumn<int>(
    'size_bytes',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _syncScopeMeta = const VerificationMeta(
    'syncScope',
  );
  @override
  late final GeneratedColumn<String> syncScope = GeneratedColumn<String>(
    'sync_scope',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(SyncScope.both),
  );
  static const VerificationMeta _versionMeta = const VerificationMeta(
    'version',
  );
  @override
  late final GeneratedColumn<int> version = GeneratedColumn<int>(
    'version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(1),
  );
  static const VerificationMeta _lastSyncedVersionMeta = const VerificationMeta(
    'lastSyncedVersion',
  );
  @override
  late final GeneratedColumn<int> lastSyncedVersion = GeneratedColumn<int>(
    'last_synced_version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _isDeletedMeta = const VerificationMeta(
    'isDeleted',
  );
  @override
  late final GeneratedColumn<int> isDeleted = GeneratedColumn<int>(
    'is_deleted',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    parentId,
    type,
    name,
    mimeType,
    blobHash,
    sizeBytes,
    syncScope,
    version,
    lastSyncedVersion,
    isDeleted,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'items';
  @override
  VerificationContext validateIntegrity(
    Insertable<VaultItem> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('parent_id')) {
      context.handle(
        _parentIdMeta,
        parentId.isAcceptableOrUnknown(data['parent_id']!, _parentIdMeta),
      );
    }
    if (data.containsKey('type')) {
      context.handle(
        _typeMeta,
        type.isAcceptableOrUnknown(data['type']!, _typeMeta),
      );
    } else if (isInserting) {
      context.missing(_typeMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('mime_type')) {
      context.handle(
        _mimeTypeMeta,
        mimeType.isAcceptableOrUnknown(data['mime_type']!, _mimeTypeMeta),
      );
    }
    if (data.containsKey('blob_hash')) {
      context.handle(
        _blobHashMeta,
        blobHash.isAcceptableOrUnknown(data['blob_hash']!, _blobHashMeta),
      );
    }
    if (data.containsKey('size_bytes')) {
      context.handle(
        _sizeBytesMeta,
        sizeBytes.isAcceptableOrUnknown(data['size_bytes']!, _sizeBytesMeta),
      );
    }
    if (data.containsKey('sync_scope')) {
      context.handle(
        _syncScopeMeta,
        syncScope.isAcceptableOrUnknown(data['sync_scope']!, _syncScopeMeta),
      );
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
      );
    }
    if (data.containsKey('last_synced_version')) {
      context.handle(
        _lastSyncedVersionMeta,
        lastSyncedVersion.isAcceptableOrUnknown(
          data['last_synced_version']!,
          _lastSyncedVersionMeta,
        ),
      );
    }
    if (data.containsKey('is_deleted')) {
      context.handle(
        _isDeletedMeta,
        isDeleted.isAcceptableOrUnknown(data['is_deleted']!, _isDeletedMeta),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  VaultItem map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return VaultItem(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      parentId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}parent_id'],
      ),
      type: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}type'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      mimeType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mime_type'],
      ),
      blobHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}blob_hash'],
      ),
      sizeBytes: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}size_bytes'],
      )!,
      syncScope: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sync_scope'],
      )!,
      version: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}version'],
      )!,
      lastSyncedVersion: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_synced_version'],
      )!,
      isDeleted: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}is_deleted'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $ItemsTable createAlias(String alias) {
    return $ItemsTable(attachedDatabase, alias);
  }
}

class VaultItem extends DataClass implements Insertable<VaultItem> {
  final String id;
  final String? parentId;
  final String type;
  final String name;
  final String? mimeType;
  final String? blobHash;
  final int sizeBytes;
  final String syncScope;
  final int version;
  final int lastSyncedVersion;
  final int isDeleted;
  final int updatedAt;
  const VaultItem({
    required this.id,
    this.parentId,
    required this.type,
    required this.name,
    this.mimeType,
    this.blobHash,
    required this.sizeBytes,
    required this.syncScope,
    required this.version,
    required this.lastSyncedVersion,
    required this.isDeleted,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    if (!nullToAbsent || parentId != null) {
      map['parent_id'] = Variable<String>(parentId);
    }
    map['type'] = Variable<String>(type);
    map['name'] = Variable<String>(name);
    if (!nullToAbsent || mimeType != null) {
      map['mime_type'] = Variable<String>(mimeType);
    }
    if (!nullToAbsent || blobHash != null) {
      map['blob_hash'] = Variable<String>(blobHash);
    }
    map['size_bytes'] = Variable<int>(sizeBytes);
    map['sync_scope'] = Variable<String>(syncScope);
    map['version'] = Variable<int>(version);
    map['last_synced_version'] = Variable<int>(lastSyncedVersion);
    map['is_deleted'] = Variable<int>(isDeleted);
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  ItemsCompanion toCompanion(bool nullToAbsent) {
    return ItemsCompanion(
      id: Value(id),
      parentId: parentId == null && nullToAbsent
          ? const Value.absent()
          : Value(parentId),
      type: Value(type),
      name: Value(name),
      mimeType: mimeType == null && nullToAbsent
          ? const Value.absent()
          : Value(mimeType),
      blobHash: blobHash == null && nullToAbsent
          ? const Value.absent()
          : Value(blobHash),
      sizeBytes: Value(sizeBytes),
      syncScope: Value(syncScope),
      version: Value(version),
      lastSyncedVersion: Value(lastSyncedVersion),
      isDeleted: Value(isDeleted),
      updatedAt: Value(updatedAt),
    );
  }

  factory VaultItem.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return VaultItem(
      id: serializer.fromJson<String>(json['id']),
      parentId: serializer.fromJson<String?>(json['parentId']),
      type: serializer.fromJson<String>(json['type']),
      name: serializer.fromJson<String>(json['name']),
      mimeType: serializer.fromJson<String?>(json['mimeType']),
      blobHash: serializer.fromJson<String?>(json['blobHash']),
      sizeBytes: serializer.fromJson<int>(json['sizeBytes']),
      syncScope: serializer.fromJson<String>(json['syncScope']),
      version: serializer.fromJson<int>(json['version']),
      lastSyncedVersion: serializer.fromJson<int>(json['lastSyncedVersion']),
      isDeleted: serializer.fromJson<int>(json['isDeleted']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'parentId': serializer.toJson<String?>(parentId),
      'type': serializer.toJson<String>(type),
      'name': serializer.toJson<String>(name),
      'mimeType': serializer.toJson<String?>(mimeType),
      'blobHash': serializer.toJson<String?>(blobHash),
      'sizeBytes': serializer.toJson<int>(sizeBytes),
      'syncScope': serializer.toJson<String>(syncScope),
      'version': serializer.toJson<int>(version),
      'lastSyncedVersion': serializer.toJson<int>(lastSyncedVersion),
      'isDeleted': serializer.toJson<int>(isDeleted),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  VaultItem copyWith({
    String? id,
    Value<String?> parentId = const Value.absent(),
    String? type,
    String? name,
    Value<String?> mimeType = const Value.absent(),
    Value<String?> blobHash = const Value.absent(),
    int? sizeBytes,
    String? syncScope,
    int? version,
    int? lastSyncedVersion,
    int? isDeleted,
    int? updatedAt,
  }) => VaultItem(
    id: id ?? this.id,
    parentId: parentId.present ? parentId.value : this.parentId,
    type: type ?? this.type,
    name: name ?? this.name,
    mimeType: mimeType.present ? mimeType.value : this.mimeType,
    blobHash: blobHash.present ? blobHash.value : this.blobHash,
    sizeBytes: sizeBytes ?? this.sizeBytes,
    syncScope: syncScope ?? this.syncScope,
    version: version ?? this.version,
    lastSyncedVersion: lastSyncedVersion ?? this.lastSyncedVersion,
    isDeleted: isDeleted ?? this.isDeleted,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  VaultItem copyWithCompanion(ItemsCompanion data) {
    return VaultItem(
      id: data.id.present ? data.id.value : this.id,
      parentId: data.parentId.present ? data.parentId.value : this.parentId,
      type: data.type.present ? data.type.value : this.type,
      name: data.name.present ? data.name.value : this.name,
      mimeType: data.mimeType.present ? data.mimeType.value : this.mimeType,
      blobHash: data.blobHash.present ? data.blobHash.value : this.blobHash,
      sizeBytes: data.sizeBytes.present ? data.sizeBytes.value : this.sizeBytes,
      syncScope: data.syncScope.present ? data.syncScope.value : this.syncScope,
      version: data.version.present ? data.version.value : this.version,
      lastSyncedVersion: data.lastSyncedVersion.present
          ? data.lastSyncedVersion.value
          : this.lastSyncedVersion,
      isDeleted: data.isDeleted.present ? data.isDeleted.value : this.isDeleted,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('VaultItem(')
          ..write('id: $id, ')
          ..write('parentId: $parentId, ')
          ..write('type: $type, ')
          ..write('name: $name, ')
          ..write('mimeType: $mimeType, ')
          ..write('blobHash: $blobHash, ')
          ..write('sizeBytes: $sizeBytes, ')
          ..write('syncScope: $syncScope, ')
          ..write('version: $version, ')
          ..write('lastSyncedVersion: $lastSyncedVersion, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    parentId,
    type,
    name,
    mimeType,
    blobHash,
    sizeBytes,
    syncScope,
    version,
    lastSyncedVersion,
    isDeleted,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is VaultItem &&
          other.id == this.id &&
          other.parentId == this.parentId &&
          other.type == this.type &&
          other.name == this.name &&
          other.mimeType == this.mimeType &&
          other.blobHash == this.blobHash &&
          other.sizeBytes == this.sizeBytes &&
          other.syncScope == this.syncScope &&
          other.version == this.version &&
          other.lastSyncedVersion == this.lastSyncedVersion &&
          other.isDeleted == this.isDeleted &&
          other.updatedAt == this.updatedAt);
}

class ItemsCompanion extends UpdateCompanion<VaultItem> {
  final Value<String> id;
  final Value<String?> parentId;
  final Value<String> type;
  final Value<String> name;
  final Value<String?> mimeType;
  final Value<String?> blobHash;
  final Value<int> sizeBytes;
  final Value<String> syncScope;
  final Value<int> version;
  final Value<int> lastSyncedVersion;
  final Value<int> isDeleted;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const ItemsCompanion({
    this.id = const Value.absent(),
    this.parentId = const Value.absent(),
    this.type = const Value.absent(),
    this.name = const Value.absent(),
    this.mimeType = const Value.absent(),
    this.blobHash = const Value.absent(),
    this.sizeBytes = const Value.absent(),
    this.syncScope = const Value.absent(),
    this.version = const Value.absent(),
    this.lastSyncedVersion = const Value.absent(),
    this.isDeleted = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ItemsCompanion.insert({
    required String id,
    this.parentId = const Value.absent(),
    required String type,
    required String name,
    this.mimeType = const Value.absent(),
    this.blobHash = const Value.absent(),
    this.sizeBytes = const Value.absent(),
    this.syncScope = const Value.absent(),
    this.version = const Value.absent(),
    this.lastSyncedVersion = const Value.absent(),
    this.isDeleted = const Value.absent(),
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       type = Value(type),
       name = Value(name),
       updatedAt = Value(updatedAt);
  static Insertable<VaultItem> custom({
    Expression<String>? id,
    Expression<String>? parentId,
    Expression<String>? type,
    Expression<String>? name,
    Expression<String>? mimeType,
    Expression<String>? blobHash,
    Expression<int>? sizeBytes,
    Expression<String>? syncScope,
    Expression<int>? version,
    Expression<int>? lastSyncedVersion,
    Expression<int>? isDeleted,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (parentId != null) 'parent_id': parentId,
      if (type != null) 'type': type,
      if (name != null) 'name': name,
      if (mimeType != null) 'mime_type': mimeType,
      if (blobHash != null) 'blob_hash': blobHash,
      if (sizeBytes != null) 'size_bytes': sizeBytes,
      if (syncScope != null) 'sync_scope': syncScope,
      if (version != null) 'version': version,
      if (lastSyncedVersion != null) 'last_synced_version': lastSyncedVersion,
      if (isDeleted != null) 'is_deleted': isDeleted,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ItemsCompanion copyWith({
    Value<String>? id,
    Value<String?>? parentId,
    Value<String>? type,
    Value<String>? name,
    Value<String?>? mimeType,
    Value<String?>? blobHash,
    Value<int>? sizeBytes,
    Value<String>? syncScope,
    Value<int>? version,
    Value<int>? lastSyncedVersion,
    Value<int>? isDeleted,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return ItemsCompanion(
      id: id ?? this.id,
      parentId: parentId ?? this.parentId,
      type: type ?? this.type,
      name: name ?? this.name,
      mimeType: mimeType ?? this.mimeType,
      blobHash: blobHash ?? this.blobHash,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      syncScope: syncScope ?? this.syncScope,
      version: version ?? this.version,
      lastSyncedVersion: lastSyncedVersion ?? this.lastSyncedVersion,
      isDeleted: isDeleted ?? this.isDeleted,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (parentId.present) {
      map['parent_id'] = Variable<String>(parentId.value);
    }
    if (type.present) {
      map['type'] = Variable<String>(type.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (mimeType.present) {
      map['mime_type'] = Variable<String>(mimeType.value);
    }
    if (blobHash.present) {
      map['blob_hash'] = Variable<String>(blobHash.value);
    }
    if (sizeBytes.present) {
      map['size_bytes'] = Variable<int>(sizeBytes.value);
    }
    if (syncScope.present) {
      map['sync_scope'] = Variable<String>(syncScope.value);
    }
    if (version.present) {
      map['version'] = Variable<int>(version.value);
    }
    if (lastSyncedVersion.present) {
      map['last_synced_version'] = Variable<int>(lastSyncedVersion.value);
    }
    if (isDeleted.present) {
      map['is_deleted'] = Variable<int>(isDeleted.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ItemsCompanion(')
          ..write('id: $id, ')
          ..write('parentId: $parentId, ')
          ..write('type: $type, ')
          ..write('name: $name, ')
          ..write('mimeType: $mimeType, ')
          ..write('blobHash: $blobHash, ')
          ..write('sizeBytes: $sizeBytes, ')
          ..write('syncScope: $syncScope, ')
          ..write('version: $version, ')
          ..write('lastSyncedVersion: $lastSyncedVersion, ')
          ..write('isDeleted: $isDeleted, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $CommandQueueTable extends CommandQueue
    with TableInfo<$CommandQueueTable, QueuedCommand> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CommandQueueTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _cmdIdMeta = const VerificationMeta('cmdId');
  @override
  late final GeneratedColumn<String> cmdId = GeneratedColumn<String>(
    'cmd_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _actionMeta = const VerificationMeta('action');
  @override
  late final GeneratedColumn<String> action = GeneratedColumn<String>(
    'action',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _itemIdMeta = const VerificationMeta('itemId');
  @override
  late final GeneratedColumn<String> itemId = GeneratedColumn<String>(
    'item_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _targetDeviceMeta = const VerificationMeta(
    'targetDevice',
  );
  @override
  late final GeneratedColumn<String> targetDevice = GeneratedColumn<String>(
    'target_device',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _statusMeta = const VerificationMeta('status');
  @override
  late final GeneratedColumn<String> status = GeneratedColumn<String>(
    'status',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(CommandStatus.pending),
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    cmdId,
    action,
    itemId,
    targetDevice,
    status,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'command_queue';
  @override
  VerificationContext validateIntegrity(
    Insertable<QueuedCommand> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('cmd_id')) {
      context.handle(
        _cmdIdMeta,
        cmdId.isAcceptableOrUnknown(data['cmd_id']!, _cmdIdMeta),
      );
    } else if (isInserting) {
      context.missing(_cmdIdMeta);
    }
    if (data.containsKey('action')) {
      context.handle(
        _actionMeta,
        action.isAcceptableOrUnknown(data['action']!, _actionMeta),
      );
    } else if (isInserting) {
      context.missing(_actionMeta);
    }
    if (data.containsKey('item_id')) {
      context.handle(
        _itemIdMeta,
        itemId.isAcceptableOrUnknown(data['item_id']!, _itemIdMeta),
      );
    } else if (isInserting) {
      context.missing(_itemIdMeta);
    }
    if (data.containsKey('target_device')) {
      context.handle(
        _targetDeviceMeta,
        targetDevice.isAcceptableOrUnknown(
          data['target_device']!,
          _targetDeviceMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_targetDeviceMeta);
    }
    if (data.containsKey('status')) {
      context.handle(
        _statusMeta,
        status.isAcceptableOrUnknown(data['status']!, _statusMeta),
      );
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {cmdId};
  @override
  QueuedCommand map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return QueuedCommand(
      cmdId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cmd_id'],
      )!,
      action: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}action'],
      )!,
      itemId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}item_id'],
      )!,
      targetDevice: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}target_device'],
      )!,
      status: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}status'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $CommandQueueTable createAlias(String alias) {
    return $CommandQueueTable(attachedDatabase, alias);
  }
}

class QueuedCommand extends DataClass implements Insertable<QueuedCommand> {
  final String cmdId;
  final String action;
  final String itemId;
  final String targetDevice;
  final String status;
  final int createdAt;
  const QueuedCommand({
    required this.cmdId,
    required this.action,
    required this.itemId,
    required this.targetDevice,
    required this.status,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['cmd_id'] = Variable<String>(cmdId);
    map['action'] = Variable<String>(action);
    map['item_id'] = Variable<String>(itemId);
    map['target_device'] = Variable<String>(targetDevice);
    map['status'] = Variable<String>(status);
    map['created_at'] = Variable<int>(createdAt);
    return map;
  }

  CommandQueueCompanion toCompanion(bool nullToAbsent) {
    return CommandQueueCompanion(
      cmdId: Value(cmdId),
      action: Value(action),
      itemId: Value(itemId),
      targetDevice: Value(targetDevice),
      status: Value(status),
      createdAt: Value(createdAt),
    );
  }

  factory QueuedCommand.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return QueuedCommand(
      cmdId: serializer.fromJson<String>(json['cmdId']),
      action: serializer.fromJson<String>(json['action']),
      itemId: serializer.fromJson<String>(json['itemId']),
      targetDevice: serializer.fromJson<String>(json['targetDevice']),
      status: serializer.fromJson<String>(json['status']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'cmdId': serializer.toJson<String>(cmdId),
      'action': serializer.toJson<String>(action),
      'itemId': serializer.toJson<String>(itemId),
      'targetDevice': serializer.toJson<String>(targetDevice),
      'status': serializer.toJson<String>(status),
      'createdAt': serializer.toJson<int>(createdAt),
    };
  }

  QueuedCommand copyWith({
    String? cmdId,
    String? action,
    String? itemId,
    String? targetDevice,
    String? status,
    int? createdAt,
  }) => QueuedCommand(
    cmdId: cmdId ?? this.cmdId,
    action: action ?? this.action,
    itemId: itemId ?? this.itemId,
    targetDevice: targetDevice ?? this.targetDevice,
    status: status ?? this.status,
    createdAt: createdAt ?? this.createdAt,
  );
  QueuedCommand copyWithCompanion(CommandQueueCompanion data) {
    return QueuedCommand(
      cmdId: data.cmdId.present ? data.cmdId.value : this.cmdId,
      action: data.action.present ? data.action.value : this.action,
      itemId: data.itemId.present ? data.itemId.value : this.itemId,
      targetDevice: data.targetDevice.present
          ? data.targetDevice.value
          : this.targetDevice,
      status: data.status.present ? data.status.value : this.status,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('QueuedCommand(')
          ..write('cmdId: $cmdId, ')
          ..write('action: $action, ')
          ..write('itemId: $itemId, ')
          ..write('targetDevice: $targetDevice, ')
          ..write('status: $status, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(cmdId, action, itemId, targetDevice, status, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is QueuedCommand &&
          other.cmdId == this.cmdId &&
          other.action == this.action &&
          other.itemId == this.itemId &&
          other.targetDevice == this.targetDevice &&
          other.status == this.status &&
          other.createdAt == this.createdAt);
}

class CommandQueueCompanion extends UpdateCompanion<QueuedCommand> {
  final Value<String> cmdId;
  final Value<String> action;
  final Value<String> itemId;
  final Value<String> targetDevice;
  final Value<String> status;
  final Value<int> createdAt;
  final Value<int> rowid;
  const CommandQueueCompanion({
    this.cmdId = const Value.absent(),
    this.action = const Value.absent(),
    this.itemId = const Value.absent(),
    this.targetDevice = const Value.absent(),
    this.status = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CommandQueueCompanion.insert({
    required String cmdId,
    required String action,
    required String itemId,
    required String targetDevice,
    this.status = const Value.absent(),
    required int createdAt,
    this.rowid = const Value.absent(),
  }) : cmdId = Value(cmdId),
       action = Value(action),
       itemId = Value(itemId),
       targetDevice = Value(targetDevice),
       createdAt = Value(createdAt);
  static Insertable<QueuedCommand> custom({
    Expression<String>? cmdId,
    Expression<String>? action,
    Expression<String>? itemId,
    Expression<String>? targetDevice,
    Expression<String>? status,
    Expression<int>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (cmdId != null) 'cmd_id': cmdId,
      if (action != null) 'action': action,
      if (itemId != null) 'item_id': itemId,
      if (targetDevice != null) 'target_device': targetDevice,
      if (status != null) 'status': status,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CommandQueueCompanion copyWith({
    Value<String>? cmdId,
    Value<String>? action,
    Value<String>? itemId,
    Value<String>? targetDevice,
    Value<String>? status,
    Value<int>? createdAt,
    Value<int>? rowid,
  }) {
    return CommandQueueCompanion(
      cmdId: cmdId ?? this.cmdId,
      action: action ?? this.action,
      itemId: itemId ?? this.itemId,
      targetDevice: targetDevice ?? this.targetDevice,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (cmdId.present) {
      map['cmd_id'] = Variable<String>(cmdId.value);
    }
    if (action.present) {
      map['action'] = Variable<String>(action.value);
    }
    if (itemId.present) {
      map['item_id'] = Variable<String>(itemId.value);
    }
    if (targetDevice.present) {
      map['target_device'] = Variable<String>(targetDevice.value);
    }
    if (status.present) {
      map['status'] = Variable<String>(status.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CommandQueueCompanion(')
          ..write('cmdId: $cmdId, ')
          ..write('action: $action, ')
          ..write('itemId: $itemId, ')
          ..write('targetDevice: $targetDevice, ')
          ..write('status: $status, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PeerConfigTable extends PeerConfig
    with TableInfo<$PeerConfigTable, PeerRecord> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PeerConfigTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _peerDeviceIdMeta = const VerificationMeta(
    'peerDeviceId',
  );
  @override
  late final GeneratedColumn<String> peerDeviceId = GeneratedColumn<String>(
    'peer_device_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _peerNameMeta = const VerificationMeta(
    'peerName',
  );
  @override
  late final GeneratedColumn<String> peerName = GeneratedColumn<String>(
    'peer_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sharedTokenMeta = const VerificationMeta(
    'sharedToken',
  );
  @override
  late final GeneratedColumn<String> sharedToken = GeneratedColumn<String>(
    'shared_token',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _certFingerprintMeta = const VerificationMeta(
    'certFingerprint',
  );
  @override
  late final GeneratedColumn<String> certFingerprint = GeneratedColumn<String>(
    'cert_fingerprint',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lastKnownIpMeta = const VerificationMeta(
    'lastKnownIp',
  );
  @override
  late final GeneratedColumn<String> lastKnownIp = GeneratedColumn<String>(
    'last_known_ip',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _portMeta = const VerificationMeta('port');
  @override
  late final GeneratedColumn<int> port = GeneratedColumn<int>(
    'port',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(AppConstants.defaultServerPort),
  );
  static const VerificationMeta _lastSyncAtMeta = const VerificationMeta(
    'lastSyncAt',
  );
  @override
  late final GeneratedColumn<int> lastSyncAt = GeneratedColumn<int>(
    'last_sync_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    peerDeviceId,
    peerName,
    sharedToken,
    certFingerprint,
    lastKnownIp,
    port,
    lastSyncAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'peer_config';
  @override
  VerificationContext validateIntegrity(
    Insertable<PeerRecord> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('peer_device_id')) {
      context.handle(
        _peerDeviceIdMeta,
        peerDeviceId.isAcceptableOrUnknown(
          data['peer_device_id']!,
          _peerDeviceIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_peerDeviceIdMeta);
    }
    if (data.containsKey('peer_name')) {
      context.handle(
        _peerNameMeta,
        peerName.isAcceptableOrUnknown(data['peer_name']!, _peerNameMeta),
      );
    } else if (isInserting) {
      context.missing(_peerNameMeta);
    }
    if (data.containsKey('shared_token')) {
      context.handle(
        _sharedTokenMeta,
        sharedToken.isAcceptableOrUnknown(
          data['shared_token']!,
          _sharedTokenMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_sharedTokenMeta);
    }
    if (data.containsKey('cert_fingerprint')) {
      context.handle(
        _certFingerprintMeta,
        certFingerprint.isAcceptableOrUnknown(
          data['cert_fingerprint']!,
          _certFingerprintMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_certFingerprintMeta);
    }
    if (data.containsKey('last_known_ip')) {
      context.handle(
        _lastKnownIpMeta,
        lastKnownIp.isAcceptableOrUnknown(
          data['last_known_ip']!,
          _lastKnownIpMeta,
        ),
      );
    }
    if (data.containsKey('port')) {
      context.handle(
        _portMeta,
        port.isAcceptableOrUnknown(data['port']!, _portMeta),
      );
    }
    if (data.containsKey('last_sync_at')) {
      context.handle(
        _lastSyncAtMeta,
        lastSyncAt.isAcceptableOrUnknown(
          data['last_sync_at']!,
          _lastSyncAtMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {peerDeviceId};
  @override
  PeerRecord map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PeerRecord(
      peerDeviceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}peer_device_id'],
      )!,
      peerName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}peer_name'],
      )!,
      sharedToken: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}shared_token'],
      )!,
      certFingerprint: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cert_fingerprint'],
      )!,
      lastKnownIp: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_known_ip'],
      ),
      port: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}port'],
      )!,
      lastSyncAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_sync_at'],
      ),
    );
  }

  @override
  $PeerConfigTable createAlias(String alias) {
    return $PeerConfigTable(attachedDatabase, alias);
  }
}

class PeerRecord extends DataClass implements Insertable<PeerRecord> {
  final String peerDeviceId;
  final String peerName;
  final String sharedToken;
  final String certFingerprint;
  final String? lastKnownIp;
  final int port;
  final int? lastSyncAt;
  const PeerRecord({
    required this.peerDeviceId,
    required this.peerName,
    required this.sharedToken,
    required this.certFingerprint,
    this.lastKnownIp,
    required this.port,
    this.lastSyncAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['peer_device_id'] = Variable<String>(peerDeviceId);
    map['peer_name'] = Variable<String>(peerName);
    map['shared_token'] = Variable<String>(sharedToken);
    map['cert_fingerprint'] = Variable<String>(certFingerprint);
    if (!nullToAbsent || lastKnownIp != null) {
      map['last_known_ip'] = Variable<String>(lastKnownIp);
    }
    map['port'] = Variable<int>(port);
    if (!nullToAbsent || lastSyncAt != null) {
      map['last_sync_at'] = Variable<int>(lastSyncAt);
    }
    return map;
  }

  PeerConfigCompanion toCompanion(bool nullToAbsent) {
    return PeerConfigCompanion(
      peerDeviceId: Value(peerDeviceId),
      peerName: Value(peerName),
      sharedToken: Value(sharedToken),
      certFingerprint: Value(certFingerprint),
      lastKnownIp: lastKnownIp == null && nullToAbsent
          ? const Value.absent()
          : Value(lastKnownIp),
      port: Value(port),
      lastSyncAt: lastSyncAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastSyncAt),
    );
  }

  factory PeerRecord.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PeerRecord(
      peerDeviceId: serializer.fromJson<String>(json['peerDeviceId']),
      peerName: serializer.fromJson<String>(json['peerName']),
      sharedToken: serializer.fromJson<String>(json['sharedToken']),
      certFingerprint: serializer.fromJson<String>(json['certFingerprint']),
      lastKnownIp: serializer.fromJson<String?>(json['lastKnownIp']),
      port: serializer.fromJson<int>(json['port']),
      lastSyncAt: serializer.fromJson<int?>(json['lastSyncAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'peerDeviceId': serializer.toJson<String>(peerDeviceId),
      'peerName': serializer.toJson<String>(peerName),
      'sharedToken': serializer.toJson<String>(sharedToken),
      'certFingerprint': serializer.toJson<String>(certFingerprint),
      'lastKnownIp': serializer.toJson<String?>(lastKnownIp),
      'port': serializer.toJson<int>(port),
      'lastSyncAt': serializer.toJson<int?>(lastSyncAt),
    };
  }

  PeerRecord copyWith({
    String? peerDeviceId,
    String? peerName,
    String? sharedToken,
    String? certFingerprint,
    Value<String?> lastKnownIp = const Value.absent(),
    int? port,
    Value<int?> lastSyncAt = const Value.absent(),
  }) => PeerRecord(
    peerDeviceId: peerDeviceId ?? this.peerDeviceId,
    peerName: peerName ?? this.peerName,
    sharedToken: sharedToken ?? this.sharedToken,
    certFingerprint: certFingerprint ?? this.certFingerprint,
    lastKnownIp: lastKnownIp.present ? lastKnownIp.value : this.lastKnownIp,
    port: port ?? this.port,
    lastSyncAt: lastSyncAt.present ? lastSyncAt.value : this.lastSyncAt,
  );
  PeerRecord copyWithCompanion(PeerConfigCompanion data) {
    return PeerRecord(
      peerDeviceId: data.peerDeviceId.present
          ? data.peerDeviceId.value
          : this.peerDeviceId,
      peerName: data.peerName.present ? data.peerName.value : this.peerName,
      sharedToken: data.sharedToken.present
          ? data.sharedToken.value
          : this.sharedToken,
      certFingerprint: data.certFingerprint.present
          ? data.certFingerprint.value
          : this.certFingerprint,
      lastKnownIp: data.lastKnownIp.present
          ? data.lastKnownIp.value
          : this.lastKnownIp,
      port: data.port.present ? data.port.value : this.port,
      lastSyncAt: data.lastSyncAt.present
          ? data.lastSyncAt.value
          : this.lastSyncAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PeerRecord(')
          ..write('peerDeviceId: $peerDeviceId, ')
          ..write('peerName: $peerName, ')
          ..write('sharedToken: $sharedToken, ')
          ..write('certFingerprint: $certFingerprint, ')
          ..write('lastKnownIp: $lastKnownIp, ')
          ..write('port: $port, ')
          ..write('lastSyncAt: $lastSyncAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    peerDeviceId,
    peerName,
    sharedToken,
    certFingerprint,
    lastKnownIp,
    port,
    lastSyncAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PeerRecord &&
          other.peerDeviceId == this.peerDeviceId &&
          other.peerName == this.peerName &&
          other.sharedToken == this.sharedToken &&
          other.certFingerprint == this.certFingerprint &&
          other.lastKnownIp == this.lastKnownIp &&
          other.port == this.port &&
          other.lastSyncAt == this.lastSyncAt);
}

class PeerConfigCompanion extends UpdateCompanion<PeerRecord> {
  final Value<String> peerDeviceId;
  final Value<String> peerName;
  final Value<String> sharedToken;
  final Value<String> certFingerprint;
  final Value<String?> lastKnownIp;
  final Value<int> port;
  final Value<int?> lastSyncAt;
  final Value<int> rowid;
  const PeerConfigCompanion({
    this.peerDeviceId = const Value.absent(),
    this.peerName = const Value.absent(),
    this.sharedToken = const Value.absent(),
    this.certFingerprint = const Value.absent(),
    this.lastKnownIp = const Value.absent(),
    this.port = const Value.absent(),
    this.lastSyncAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PeerConfigCompanion.insert({
    required String peerDeviceId,
    required String peerName,
    required String sharedToken,
    required String certFingerprint,
    this.lastKnownIp = const Value.absent(),
    this.port = const Value.absent(),
    this.lastSyncAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : peerDeviceId = Value(peerDeviceId),
       peerName = Value(peerName),
       sharedToken = Value(sharedToken),
       certFingerprint = Value(certFingerprint);
  static Insertable<PeerRecord> custom({
    Expression<String>? peerDeviceId,
    Expression<String>? peerName,
    Expression<String>? sharedToken,
    Expression<String>? certFingerprint,
    Expression<String>? lastKnownIp,
    Expression<int>? port,
    Expression<int>? lastSyncAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (peerDeviceId != null) 'peer_device_id': peerDeviceId,
      if (peerName != null) 'peer_name': peerName,
      if (sharedToken != null) 'shared_token': sharedToken,
      if (certFingerprint != null) 'cert_fingerprint': certFingerprint,
      if (lastKnownIp != null) 'last_known_ip': lastKnownIp,
      if (port != null) 'port': port,
      if (lastSyncAt != null) 'last_sync_at': lastSyncAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PeerConfigCompanion copyWith({
    Value<String>? peerDeviceId,
    Value<String>? peerName,
    Value<String>? sharedToken,
    Value<String>? certFingerprint,
    Value<String?>? lastKnownIp,
    Value<int>? port,
    Value<int?>? lastSyncAt,
    Value<int>? rowid,
  }) {
    return PeerConfigCompanion(
      peerDeviceId: peerDeviceId ?? this.peerDeviceId,
      peerName: peerName ?? this.peerName,
      sharedToken: sharedToken ?? this.sharedToken,
      certFingerprint: certFingerprint ?? this.certFingerprint,
      lastKnownIp: lastKnownIp ?? this.lastKnownIp,
      port: port ?? this.port,
      lastSyncAt: lastSyncAt ?? this.lastSyncAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (peerDeviceId.present) {
      map['peer_device_id'] = Variable<String>(peerDeviceId.value);
    }
    if (peerName.present) {
      map['peer_name'] = Variable<String>(peerName.value);
    }
    if (sharedToken.present) {
      map['shared_token'] = Variable<String>(sharedToken.value);
    }
    if (certFingerprint.present) {
      map['cert_fingerprint'] = Variable<String>(certFingerprint.value);
    }
    if (lastKnownIp.present) {
      map['last_known_ip'] = Variable<String>(lastKnownIp.value);
    }
    if (port.present) {
      map['port'] = Variable<int>(port.value);
    }
    if (lastSyncAt.present) {
      map['last_sync_at'] = Variable<int>(lastSyncAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PeerConfigCompanion(')
          ..write('peerDeviceId: $peerDeviceId, ')
          ..write('peerName: $peerName, ')
          ..write('sharedToken: $sharedToken, ')
          ..write('certFingerprint: $certFingerprint, ')
          ..write('lastKnownIp: $lastKnownIp, ')
          ..write('port: $port, ')
          ..write('lastSyncAt: $lastSyncAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AppSettingsTable extends AppSettings
    with TableInfo<$AppSettingsTable, AppSetting> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AppSettingsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueMeta = const VerificationMeta('value');
  @override
  late final GeneratedColumn<String> value = GeneratedColumn<String>(
    'value',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [key, value];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'app_settings';
  @override
  VerificationContext validateIntegrity(
    Insertable<AppSetting> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('value')) {
      context.handle(
        _valueMeta,
        value.isAcceptableOrUnknown(data['value']!, _valueMeta),
      );
    } else if (isInserting) {
      context.missing(_valueMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  AppSetting map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AppSetting(
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      value: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}value'],
      )!,
    );
  }

  @override
  $AppSettingsTable createAlias(String alias) {
    return $AppSettingsTable(attachedDatabase, alias);
  }
}

class AppSetting extends DataClass implements Insertable<AppSetting> {
  final String key;
  final String value;
  const AppSetting({required this.key, required this.value});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['value'] = Variable<String>(value);
    return map;
  }

  AppSettingsCompanion toCompanion(bool nullToAbsent) {
    return AppSettingsCompanion(key: Value(key), value: Value(value));
  }

  factory AppSetting.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AppSetting(
      key: serializer.fromJson<String>(json['key']),
      value: serializer.fromJson<String>(json['value']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'value': serializer.toJson<String>(value),
    };
  }

  AppSetting copyWith({String? key, String? value}) =>
      AppSetting(key: key ?? this.key, value: value ?? this.value);
  AppSetting copyWithCompanion(AppSettingsCompanion data) {
    return AppSetting(
      key: data.key.present ? data.key.value : this.key,
      value: data.value.present ? data.value.value : this.value,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AppSetting(')
          ..write('key: $key, ')
          ..write('value: $value')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, value);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AppSetting &&
          other.key == this.key &&
          other.value == this.value);
}

class AppSettingsCompanion extends UpdateCompanion<AppSetting> {
  final Value<String> key;
  final Value<String> value;
  final Value<int> rowid;
  const AppSettingsCompanion({
    this.key = const Value.absent(),
    this.value = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AppSettingsCompanion.insert({
    required String key,
    required String value,
    this.rowid = const Value.absent(),
  }) : key = Value(key),
       value = Value(value);
  static Insertable<AppSetting> custom({
    Expression<String>? key,
    Expression<String>? value,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (value != null) 'value': value,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AppSettingsCompanion copyWith({
    Value<String>? key,
    Value<String>? value,
    Value<int>? rowid,
  }) {
    return AppSettingsCompanion(
      key: key ?? this.key,
      value: value ?? this.value,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (value.present) {
      map['value'] = Variable<String>(value.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AppSettingsCompanion(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $ItemsTable items = $ItemsTable(this);
  late final $CommandQueueTable commandQueue = $CommandQueueTable(this);
  late final $PeerConfigTable peerConfig = $PeerConfigTable(this);
  late final $AppSettingsTable appSettings = $AppSettingsTable(this);
  late final VaultDao vaultDao = VaultDao(this as AppDatabase);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    items,
    commandQueue,
    peerConfig,
    appSettings,
  ];
}

typedef $$ItemsTableCreateCompanionBuilder = ItemsCompanion Function({
  required String id,
  Value<String?> parentId,
  required String type,
  required String name,
  Value<String?> mimeType,
  Value<String?> blobHash,
  Value<int> sizeBytes,
  Value<String> syncScope,
  Value<int> version,
  Value<int> lastSyncedVersion,
  Value<int> isDeleted,
  required int updatedAt,
  Value<int> rowid,
});
typedef $$ItemsTableUpdateCompanionBuilder = ItemsCompanion Function({
  Value<String> id,
  Value<String?> parentId,
  Value<String> type,
  Value<String> name,
  Value<String?> mimeType,
  Value<String?> blobHash,
  Value<int> sizeBytes,
  Value<String> syncScope,
  Value<int> version,
  Value<int> lastSyncedVersion,
  Value<int> isDeleted,
  Value<int> updatedAt,
  Value<int> rowid,
});

class $$ItemsTableFilterComposer extends Composer<_$AppDatabase, $ItemsTable> {
  $$ItemsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get parentId => $composableBuilder(
    column: $table.parentId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mimeType => $composableBuilder(
    column: $table.mimeType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get blobHash => $composableBuilder(
    column: $table.blobHash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sizeBytes => $composableBuilder(
    column: $table.sizeBytes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get syncScope => $composableBuilder(
    column: $table.syncScope,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastSyncedVersion => $composableBuilder(
    column: $table.lastSyncedVersion,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ItemsTableOrderingComposer
    extends Composer<_$AppDatabase, $ItemsTable> {
  $$ItemsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get parentId => $composableBuilder(
    column: $table.parentId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mimeType => $composableBuilder(
    column: $table.mimeType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get blobHash => $composableBuilder(
    column: $table.blobHash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sizeBytes => $composableBuilder(
    column: $table.sizeBytes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get syncScope => $composableBuilder(
    column: $table.syncScope,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastSyncedVersion => $composableBuilder(
    column: $table.lastSyncedVersion,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get isDeleted => $composableBuilder(
    column: $table.isDeleted,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ItemsTableAnnotationComposer
    extends Composer<_$AppDatabase, $ItemsTable> {
  $$ItemsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get parentId =>
      $composableBuilder(column: $table.parentId, builder: (column) => column);

  GeneratedColumn<String> get type =>
      $composableBuilder(column: $table.type, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get mimeType =>
      $composableBuilder(column: $table.mimeType, builder: (column) => column);

  GeneratedColumn<String> get blobHash =>
      $composableBuilder(column: $table.blobHash, builder: (column) => column);

  GeneratedColumn<int> get sizeBytes =>
      $composableBuilder(column: $table.sizeBytes, builder: (column) => column);

  GeneratedColumn<String> get syncScope =>
      $composableBuilder(column: $table.syncScope, builder: (column) => column);

  GeneratedColumn<int> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);

  GeneratedColumn<int> get lastSyncedVersion => $composableBuilder(
    column: $table.lastSyncedVersion,
    builder: (column) => column,
  );

  GeneratedColumn<int> get isDeleted =>
      $composableBuilder(column: $table.isDeleted, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$ItemsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ItemsTable,
          VaultItem,
          $$ItemsTableFilterComposer,
          $$ItemsTableOrderingComposer,
          $$ItemsTableAnnotationComposer,
          $$ItemsTableCreateCompanionBuilder,
          $$ItemsTableUpdateCompanionBuilder,
          (VaultItem, BaseReferences<_$AppDatabase, $ItemsTable, VaultItem>),
          VaultItem,
          PrefetchHooks Function()
        > {
  $$ItemsTableTableManager(_$AppDatabase db, $ItemsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ItemsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ItemsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ItemsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String?> parentId = const Value.absent(),
                Value<String> type = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String?> mimeType = const Value.absent(),
                Value<String?> blobHash = const Value.absent(),
                Value<int> sizeBytes = const Value.absent(),
                Value<String> syncScope = const Value.absent(),
                Value<int> version = const Value.absent(),
                Value<int> lastSyncedVersion = const Value.absent(),
                Value<int> isDeleted = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ItemsCompanion(
                id: id,
                parentId: parentId,
                type: type,
                name: name,
                mimeType: mimeType,
                blobHash: blobHash,
                sizeBytes: sizeBytes,
                syncScope: syncScope,
                version: version,
                lastSyncedVersion: lastSyncedVersion,
                isDeleted: isDeleted,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                Value<String?> parentId = const Value.absent(),
                required String type,
                required String name,
                Value<String?> mimeType = const Value.absent(),
                Value<String?> blobHash = const Value.absent(),
                Value<int> sizeBytes = const Value.absent(),
                Value<String> syncScope = const Value.absent(),
                Value<int> version = const Value.absent(),
                Value<int> lastSyncedVersion = const Value.absent(),
                Value<int> isDeleted = const Value.absent(),
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => ItemsCompanion.insert(
                id: id,
                parentId: parentId,
                type: type,
                name: name,
                mimeType: mimeType,
                blobHash: blobHash,
                sizeBytes: sizeBytes,
                syncScope: syncScope,
                version: version,
                lastSyncedVersion: lastSyncedVersion,
                isDeleted: isDeleted,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ItemsTable, VaultItem>(table),
                  BaseReferences<_$AppDatabase, $ItemsTable, VaultItem>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ItemsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ItemsTable,
      VaultItem,
      $$ItemsTableFilterComposer,
      $$ItemsTableOrderingComposer,
      $$ItemsTableAnnotationComposer,
      $$ItemsTableCreateCompanionBuilder,
      $$ItemsTableUpdateCompanionBuilder,
      (VaultItem, BaseReferences<_$AppDatabase, $ItemsTable, VaultItem>),
      VaultItem,
      PrefetchHooks Function()
    >;
typedef $$CommandQueueTableCreateCompanionBuilder =
    CommandQueueCompanion Function({
      required String cmdId,
      required String action,
      required String itemId,
      required String targetDevice,
      Value<String> status,
      required int createdAt,
      Value<int> rowid,
    });
typedef $$CommandQueueTableUpdateCompanionBuilder =
    CommandQueueCompanion Function({
      Value<String> cmdId,
      Value<String> action,
      Value<String> itemId,
      Value<String> targetDevice,
      Value<String> status,
      Value<int> createdAt,
      Value<int> rowid,
    });

class $$CommandQueueTableFilterComposer
    extends Composer<_$AppDatabase, $CommandQueueTable> {
  $$CommandQueueTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get cmdId => $composableBuilder(
    column: $table.cmdId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get action => $composableBuilder(
    column: $table.action,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get itemId => $composableBuilder(
    column: $table.itemId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get targetDevice => $composableBuilder(
    column: $table.targetDevice,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$CommandQueueTableOrderingComposer
    extends Composer<_$AppDatabase, $CommandQueueTable> {
  $$CommandQueueTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get cmdId => $composableBuilder(
    column: $table.cmdId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get action => $composableBuilder(
    column: $table.action,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get itemId => $composableBuilder(
    column: $table.itemId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get targetDevice => $composableBuilder(
    column: $table.targetDevice,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get status => $composableBuilder(
    column: $table.status,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$CommandQueueTableAnnotationComposer
    extends Composer<_$AppDatabase, $CommandQueueTable> {
  $$CommandQueueTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get cmdId =>
      $composableBuilder(column: $table.cmdId, builder: (column) => column);

  GeneratedColumn<String> get action =>
      $composableBuilder(column: $table.action, builder: (column) => column);

  GeneratedColumn<String> get itemId =>
      $composableBuilder(column: $table.itemId, builder: (column) => column);

  GeneratedColumn<String> get targetDevice => $composableBuilder(
    column: $table.targetDevice,
    builder: (column) => column,
  );

  GeneratedColumn<String> get status =>
      $composableBuilder(column: $table.status, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);
}

class $$CommandQueueTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $CommandQueueTable,
          QueuedCommand,
          $$CommandQueueTableFilterComposer,
          $$CommandQueueTableOrderingComposer,
          $$CommandQueueTableAnnotationComposer,
          $$CommandQueueTableCreateCompanionBuilder,
          $$CommandQueueTableUpdateCompanionBuilder,
          (
            QueuedCommand,
            BaseReferences<_$AppDatabase, $CommandQueueTable, QueuedCommand>,
          ),
          QueuedCommand,
          PrefetchHooks Function()
        > {
  $$CommandQueueTableTableManager(_$AppDatabase db, $CommandQueueTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CommandQueueTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CommandQueueTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CommandQueueTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> cmdId = const Value.absent(),
                Value<String> action = const Value.absent(),
                Value<String> itemId = const Value.absent(),
                Value<String> targetDevice = const Value.absent(),
                Value<String> status = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CommandQueueCompanion(
                cmdId: cmdId,
                action: action,
                itemId: itemId,
                targetDevice: targetDevice,
                status: status,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String cmdId,
                required String action,
                required String itemId,
                required String targetDevice,
                Value<String> status = const Value.absent(),
                required int createdAt,
                Value<int> rowid = const Value.absent(),
              }) => CommandQueueCompanion.insert(
                cmdId: cmdId,
                action: action,
                itemId: itemId,
                targetDevice: targetDevice,
                status: status,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$CommandQueueTable, QueuedCommand>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $CommandQueueTable,
                    QueuedCommand
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$CommandQueueTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $CommandQueueTable,
      QueuedCommand,
      $$CommandQueueTableFilterComposer,
      $$CommandQueueTableOrderingComposer,
      $$CommandQueueTableAnnotationComposer,
      $$CommandQueueTableCreateCompanionBuilder,
      $$CommandQueueTableUpdateCompanionBuilder,
      (
        QueuedCommand,
        BaseReferences<_$AppDatabase, $CommandQueueTable, QueuedCommand>,
      ),
      QueuedCommand,
      PrefetchHooks Function()
    >;
typedef $$PeerConfigTableCreateCompanionBuilder = PeerConfigCompanion Function({
  required String peerDeviceId,
  required String peerName,
  required String sharedToken,
  required String certFingerprint,
  Value<String?> lastKnownIp,
  Value<int> port,
  Value<int?> lastSyncAt,
  Value<int> rowid,
});
typedef $$PeerConfigTableUpdateCompanionBuilder = PeerConfigCompanion Function({
  Value<String> peerDeviceId,
  Value<String> peerName,
  Value<String> sharedToken,
  Value<String> certFingerprint,
  Value<String?> lastKnownIp,
  Value<int> port,
  Value<int?> lastSyncAt,
  Value<int> rowid,
});

class $$PeerConfigTableFilterComposer
    extends Composer<_$AppDatabase, $PeerConfigTable> {
  $$PeerConfigTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get peerDeviceId => $composableBuilder(
    column: $table.peerDeviceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get peerName => $composableBuilder(
    column: $table.peerName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sharedToken => $composableBuilder(
    column: $table.sharedToken,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get certFingerprint => $composableBuilder(
    column: $table.certFingerprint,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastKnownIp => $composableBuilder(
    column: $table.lastKnownIp,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get port => $composableBuilder(
    column: $table.port,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastSyncAt => $composableBuilder(
    column: $table.lastSyncAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$PeerConfigTableOrderingComposer
    extends Composer<_$AppDatabase, $PeerConfigTable> {
  $$PeerConfigTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get peerDeviceId => $composableBuilder(
    column: $table.peerDeviceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get peerName => $composableBuilder(
    column: $table.peerName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sharedToken => $composableBuilder(
    column: $table.sharedToken,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get certFingerprint => $composableBuilder(
    column: $table.certFingerprint,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastKnownIp => $composableBuilder(
    column: $table.lastKnownIp,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get port => $composableBuilder(
    column: $table.port,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastSyncAt => $composableBuilder(
    column: $table.lastSyncAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$PeerConfigTableAnnotationComposer
    extends Composer<_$AppDatabase, $PeerConfigTable> {
  $$PeerConfigTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get peerDeviceId => $composableBuilder(
    column: $table.peerDeviceId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get peerName =>
      $composableBuilder(column: $table.peerName, builder: (column) => column);

  GeneratedColumn<String> get sharedToken => $composableBuilder(
    column: $table.sharedToken,
    builder: (column) => column,
  );

  GeneratedColumn<String> get certFingerprint => $composableBuilder(
    column: $table.certFingerprint,
    builder: (column) => column,
  );

  GeneratedColumn<String> get lastKnownIp => $composableBuilder(
    column: $table.lastKnownIp,
    builder: (column) => column,
  );

  GeneratedColumn<int> get port =>
      $composableBuilder(column: $table.port, builder: (column) => column);

  GeneratedColumn<int> get lastSyncAt => $composableBuilder(
    column: $table.lastSyncAt,
    builder: (column) => column,
  );
}

class $$PeerConfigTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $PeerConfigTable,
          PeerRecord,
          $$PeerConfigTableFilterComposer,
          $$PeerConfigTableOrderingComposer,
          $$PeerConfigTableAnnotationComposer,
          $$PeerConfigTableCreateCompanionBuilder,
          $$PeerConfigTableUpdateCompanionBuilder,
          (
            PeerRecord,
            BaseReferences<_$AppDatabase, $PeerConfigTable, PeerRecord>,
          ),
          PeerRecord,
          PrefetchHooks Function()
        > {
  $$PeerConfigTableTableManager(_$AppDatabase db, $PeerConfigTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PeerConfigTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PeerConfigTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PeerConfigTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> peerDeviceId = const Value.absent(),
                Value<String> peerName = const Value.absent(),
                Value<String> sharedToken = const Value.absent(),
                Value<String> certFingerprint = const Value.absent(),
                Value<String?> lastKnownIp = const Value.absent(),
                Value<int> port = const Value.absent(),
                Value<int?> lastSyncAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PeerConfigCompanion(
                peerDeviceId: peerDeviceId,
                peerName: peerName,
                sharedToken: sharedToken,
                certFingerprint: certFingerprint,
                lastKnownIp: lastKnownIp,
                port: port,
                lastSyncAt: lastSyncAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String peerDeviceId,
                required String peerName,
                required String sharedToken,
                required String certFingerprint,
                Value<String?> lastKnownIp = const Value.absent(),
                Value<int> port = const Value.absent(),
                Value<int?> lastSyncAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PeerConfigCompanion.insert(
                peerDeviceId: peerDeviceId,
                peerName: peerName,
                sharedToken: sharedToken,
                certFingerprint: certFingerprint,
                lastKnownIp: lastKnownIp,
                port: port,
                lastSyncAt: lastSyncAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PeerConfigTable, PeerRecord>(table),
                  BaseReferences<_$AppDatabase, $PeerConfigTable, PeerRecord>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$PeerConfigTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $PeerConfigTable,
      PeerRecord,
      $$PeerConfigTableFilterComposer,
      $$PeerConfigTableOrderingComposer,
      $$PeerConfigTableAnnotationComposer,
      $$PeerConfigTableCreateCompanionBuilder,
      $$PeerConfigTableUpdateCompanionBuilder,
      (PeerRecord, BaseReferences<_$AppDatabase, $PeerConfigTable, PeerRecord>),
      PeerRecord,
      PrefetchHooks Function()
    >;
typedef $$AppSettingsTableCreateCompanionBuilder =
    AppSettingsCompanion Function({
      required String key,
      required String value,
      Value<int> rowid,
    });
typedef $$AppSettingsTableUpdateCompanionBuilder =
    AppSettingsCompanion Function({
      Value<String> key,
      Value<String> value,
      Value<int> rowid,
    });

class $$AppSettingsTableFilterComposer
    extends Composer<_$AppDatabase, $AppSettingsTable> {
  $$AppSettingsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AppSettingsTableOrderingComposer
    extends Composer<_$AppDatabase, $AppSettingsTable> {
  $$AppSettingsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AppSettingsTableAnnotationComposer
    extends Composer<_$AppDatabase, $AppSettingsTable> {
  $$AppSettingsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get value =>
      $composableBuilder(column: $table.value, builder: (column) => column);
}

class $$AppSettingsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $AppSettingsTable,
          AppSetting,
          $$AppSettingsTableFilterComposer,
          $$AppSettingsTableOrderingComposer,
          $$AppSettingsTableAnnotationComposer,
          $$AppSettingsTableCreateCompanionBuilder,
          $$AppSettingsTableUpdateCompanionBuilder,
          (
            AppSetting,
            BaseReferences<_$AppDatabase, $AppSettingsTable, AppSetting>,
          ),
          AppSetting,
          PrefetchHooks Function()
        > {
  $$AppSettingsTableTableManager(_$AppDatabase db, $AppSettingsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AppSettingsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AppSettingsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AppSettingsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> key = const Value.absent(),
            Value<String> value = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => AppSettingsCompanion(key: key, value: value, rowid: rowid),
          createCompanionCallback:
              ({
                required String key,
                required String value,
                Value<int> rowid = const Value.absent(),
              }) => AppSettingsCompanion.insert(
                key: key,
                value: value,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AppSettingsTable, AppSetting>(table),
                  BaseReferences<_$AppDatabase, $AppSettingsTable, AppSetting>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AppSettingsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $AppSettingsTable,
      AppSetting,
      $$AppSettingsTableFilterComposer,
      $$AppSettingsTableOrderingComposer,
      $$AppSettingsTableAnnotationComposer,
      $$AppSettingsTableCreateCompanionBuilder,
      $$AppSettingsTableUpdateCompanionBuilder,
      (
        AppSetting,
        BaseReferences<_$AppDatabase, $AppSettingsTable, AppSetting>,
      ),
      AppSetting,
      PrefetchHooks Function()
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$ItemsTableTableManager get items =>
      $$ItemsTableTableManager(_db, _db.items);
  $$CommandQueueTableTableManager get commandQueue =>
      $$CommandQueueTableTableManager(_db, _db.commandQueue);
  $$PeerConfigTableTableManager get peerConfig =>
      $$PeerConfigTableTableManager(_db, _db.peerConfig);
  $$AppSettingsTableTableManager get appSettings =>
      $$AppSettingsTableTableManager(_db, _db.appSettings);
}

mixin _$VaultDaoMixin on DatabaseAccessor<AppDatabase> {
  $ItemsTable get items => attachedDatabase.items;
  $CommandQueueTable get commandQueue => attachedDatabase.commandQueue;
  $PeerConfigTable get peerConfig => attachedDatabase.peerConfig;
  $AppSettingsTable get appSettings => attachedDatabase.appSettings;
  VaultDaoManager get managers => VaultDaoManager(this);
}

class VaultDaoManager {
  final _$VaultDaoMixin _db;
  VaultDaoManager(this._db);
  $$ItemsTableTableManager get items =>
      $$ItemsTableTableManager(_db.attachedDatabase, _db.items);
  $$CommandQueueTableTableManager get commandQueue =>
      $$CommandQueueTableTableManager(_db.attachedDatabase, _db.commandQueue);
  $$PeerConfigTableTableManager get peerConfig =>
      $$PeerConfigTableTableManager(_db.attachedDatabase, _db.peerConfig);
  $$AppSettingsTableTableManager get appSettings =>
      $$AppSettingsTableTableManager(_db.attachedDatabase, _db.appSettings);
}
