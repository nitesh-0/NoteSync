import 'package:uuid/uuid.dart';

import '../../core/constants.dart';
import '../../core/storage/app_database.dart';

/// Wire-format metadata record exchanged during `POST /sync/manifest`.
class SyncItemDto {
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

  const SyncItemDto({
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

  factory SyncItemDto.fromVaultItem(VaultItem item) {
    return SyncItemDto(
      id: item.id,
      parentId: item.parentId,
      type: item.type,
      name: item.name,
      mimeType: item.mimeType,
      blobHash: item.blobHash,
      sizeBytes: item.sizeBytes,
      syncScope: item.syncScope,
      version: item.version,
      lastSyncedVersion: item.lastSyncedVersion,
      isDeleted: item.isDeleted,
      updatedAt: item.updatedAt,
    );
  }

  factory SyncItemDto.fromJson(Map<String, dynamic> json) {
    return SyncItemDto(
      id: json['id'] as String,
      parentId: json['parent_id'] as String?,
      type: json['type'] as String,
      name: json['name'] as String,
      mimeType: json['mime_type'] as String?,
      blobHash: json['blob_hash'] as String?,
      sizeBytes: (json['size_bytes'] as num?)?.toInt() ?? 0,
      syncScope: (json['sync_scope'] as String?) ?? SyncScope.both,
      version: (json['version'] as num?)?.toInt() ?? 1,
      lastSyncedVersion: (json['last_synced_version'] as num?)?.toInt() ?? 0,
      isDeleted: (json['is_deleted'] as num?)?.toInt() ?? 0,
      updatedAt: (json['updated_at'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'parent_id': parentId,
        'type': type,
        'name': name,
        'mime_type': mimeType,
        'blob_hash': blobHash,
        'size_bytes': sizeBytes,
        'sync_scope': syncScope,
        'version': version,
        'last_synced_version': lastSyncedVersion,
        'is_deleted': isDeleted,
        'updated_at': updatedAt,
      };

  SyncItemDto copyWith({
    String? id,
    String? parentId,
    String? name,
    int? version,
    int? lastSyncedVersion,
    int? updatedAt,
  }) {
    return SyncItemDto(
      id: id ?? this.id,
      parentId: parentId ?? this.parentId,
      type: type,
      name: name ?? this.name,
      mimeType: mimeType,
      blobHash: blobHash,
      sizeBytes: sizeBytes,
      syncScope: syncScope,
      version: version ?? this.version,
      lastSyncedVersion: lastSyncedVersion ?? this.lastSyncedVersion,
      isDeleted: isDeleted,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}

class SyncDiffResult {
  /// Items created or modified on Phone that Laptop should upsert.
  final List<SyncItemDto> toUpload;

  /// Items created or modified on Laptop that Phone should upsert.
  final List<SyncItemDto> toDownload;

  /// New conflict-copy items generated when both sides modified an item offline.
  /// Both Laptop and Phone insert these preserving Phone's content.
  final List<SyncItemDto> conflictCopies;

  /// Items that already match (or converged with identical content/metadata).
  final List<SyncItemDto> converged;

  const SyncDiffResult({
    required this.toUpload,
    required this.toDownload,
    required this.conflictCopies,
    required this.converged,
  });
}

/// Inserts `(Phone Conflict YYYY-MM-DD)` before any file extension so
/// `Notes.md` becomes `Notes (Phone Conflict 2026-12-30).md`.
String buildConflictCopyName(String originalName, DateTime date) {
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  final suffix = ' (Phone Conflict $y-$m-$d)';

  final dotIndex = originalName.lastIndexOf('.');
  if (dotIndex > 0 && dotIndex < originalName.length - 1) {
    final stem = originalName.substring(0, dotIndex);
    final ext = originalName.substring(dotIndex);
    return '$stem$suffix$ext';
  }
  return '$originalName$suffix';
}

/// Pure Dart manifest diff engine comparing Phone vs Laptop items for
/// `sync_scope == 'both'`. Never uses wall-clock timestamps for conflict
/// detection — only monotonic `version` integers and SHA-256 `blob_hash`.
SyncDiffResult computeSyncDiff({
  required List<SyncItemDto> phoneItems,
  required List<SyncItemDto> laptopItems,
  DateTime? now,
  String Function()? idGenerator,
}) {
  final uuid = const Uuid();
  final nextId = idGenerator ?? uuid.v4;
  final timestamp = now ?? DateTime.now();
  final nowMs = timestamp.millisecondsSinceEpoch;

  final phoneById = {
    for (final item in phoneItems)
      if (item.syncScope == SyncScope.both && item.isDeleted == 0) item.id: item,
  };
  final laptopById = {
    for (final item in laptopItems)
      if (item.syncScope == SyncScope.both && item.isDeleted == 0) item.id: item,
  };

  // Track IDs explicitly marked local-only or deleted on either side so a peer
  // never resurrects them during manifest diff.
  final excludedIds = <String>{
    for (final item in phoneItems)
      if (item.syncScope != SyncScope.both || item.isDeleted == 1) item.id,
    for (final item in laptopItems)
      if (item.syncScope != SyncScope.both || item.isDeleted == 1) item.id,
  };

  final toUpload = <SyncItemDto>[];
  final toDownload = <SyncItemDto>[];
  final conflictCopies = <SyncItemDto>[];
  final converged = <SyncItemDto>[];

  final allIds = <String>{...phoneById.keys, ...laptopById.keys};

  for (final id in allIds) {
    if (excludedIds.contains(id)) continue;

    final phone = phoneById[id];
    final laptop = laptopById[id];

    if (phone != null && laptop == null) {
      toUpload.add(phone);
      continue;
    }

    if (laptop != null && phone == null) {
      toDownload.add(laptop);
      continue;
    }

    final pItem = phone!;
    final lItem = laptop!;

    final phoneDirty = pItem.version > pItem.lastSyncedVersion;
    final laptopDirty = lItem.version > lItem.lastSyncedVersion;

    final contentAndMetaEqual = pItem.blobHash == lItem.blobHash &&
        pItem.name == lItem.name &&
        pItem.parentId == lItem.parentId;

    if (!phoneDirty && !laptopDirty) {
      if (contentAndMetaEqual) {
        converged.add(lItem);
      } else {
        // Fallback when versions match baseline but state diverged: keep laptop.
        toDownload.add(lItem);
      }
      continue;
    }

    if (phoneDirty && !laptopDirty) {
      toUpload.add(pItem);
      continue;
    }

    if (laptopDirty && !phoneDirty) {
      toDownload.add(lItem);
      continue;
    }

    // Both sides modified since their last sync!
    if (contentAndMetaEqual) {
      // Identical convergence: no conflict copy needed.
      converged.add(lItem);
    } else if (pItem.type == ItemType.folder) {
      // For folders, keep laptop's metadata to preserve subtree hierarchy.
      toDownload.add(lItem);
    } else if (pItem.id == kCanonicalHomePageId &&
        pItem.sizeBytes == 0 &&
        lItem.sizeBytes > 0) {
      // Pristine empty Home on phone vs written Home on laptop -> keep laptop.
      toDownload.add(lItem);
    } else if (pItem.id == kCanonicalHomePageId &&
        lItem.sizeBytes == 0 &&
        pItem.sizeBytes > 0) {
      // Pristine empty Home on laptop vs written Home on phone -> keep phone.
      toUpload.add(pItem);
    } else {
      // Simultaneous offline edit conflict:
      // Keep laptop copy as the canonical ID, and create a new conflict copy
      // preserving the phone's content/blob.
      final conflictItem = SyncItemDto(
        id: nextId(),
        parentId: pItem.parentId,
        type: pItem.type,
        name: buildConflictCopyName(pItem.name, timestamp),
        mimeType: pItem.mimeType,
        blobHash: pItem.blobHash,
        sizeBytes: pItem.sizeBytes,
        syncScope: SyncScope.both,
        version: 1,
        lastSyncedVersion: 0,
        isDeleted: 0,
        updatedAt: nowMs,
      );
      toDownload.add(lItem);
      conflictCopies.add(conflictItem);
    }
  }

  return SyncDiffResult(
    toUpload: sortParentBeforeChild(toUpload),
    toDownload: sortParentBeforeChild(toDownload),
    conflictCopies: sortParentBeforeChild(conflictCopies),
    converged: converged,
  );
}

/// Orders folders before non-folders and parents before children so inserts
/// never reference an uncreated parent folder during sync apply.
List<SyncItemDto> sortParentBeforeChild(List<SyncItemDto> items) {
  final byId = {for (final item in items) item.id: item};
  final depthCache = <String, int>{};

  int depthOf(SyncItemDto item, Set<String> visiting) {
    final cached = depthCache[item.id];
    if (cached != null) return cached;
    if (!visiting.add(item.id)) return 0; // cycle guard
    final parentId = item.parentId;
    final parent = parentId != null ? byId[parentId] : null;
    final depth = parent == null ? 0 : depthOf(parent, visiting) + 1;
    visiting.remove(item.id);
    depthCache[item.id] = depth;
    return depth;
  }

  final sorted = List<SyncItemDto>.from(items);
  sorted.sort((a, b) {
    final da = depthOf(a, <String>{});
    final db = depthOf(b, <String>{});
    if (da != db) return da.compareTo(db);
    final aFolder = a.type == ItemType.folder ? 0 : 1;
    final bFolder = b.type == ItemType.folder ? 0 : 1;
    if (aFolder != bFolder) return aFolder.compareTo(bFolder);
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
  return sorted;
}
