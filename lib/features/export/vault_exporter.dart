import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;

import '../../core/constants.dart';
import '../../core/storage/app_database.dart';
import '../../core/storage/blob_storage.dart';
import '../../core/utils/file_utils.dart';

class VaultExportResult {
  final Directory destinationDir;
  final int foldersCreated;
  final int notesExported;
  final int filesExported;
  final int skippedMissingBlobs;

  const VaultExportResult({
    required this.destinationDir,
    required this.foldersCreated,
    required this.notesExported,
    required this.filesExported,
    required this.skippedMissingBlobs,
  });

  int get totalExported => notesExported + filesExported;
}

/// Zero-lock-in exporter writing the non-deleted LocalVault hierarchy to a
/// real OS folder tree (nested folders, `.md` notes, and raw imported files).
class VaultExporter {
  final AppDatabase db;
  final BlobStorage blobStorage;

  VaultExporter({
    required this.db,
    required this.blobStorage,
  });

  /// Prompts the user for a destination folder and exports the entire vault.
  /// Returns `null` if the user cancels the folder picker.
  Future<VaultExportResult?> pickAndExport() async {
    final uri = await FilePicker.pickDirectory(
      dialogTitle: 'Choose Export Folder for LocalVault Backup',
    );
    if (uri == null) return null;
    if (uri.scheme != 'file') {
      throw UnsupportedError(
        'Selected location ($uri) is not a directly writable filesystem directory.',
      );
    }
    return exportToDirectory(Directory(uri.toFilePath()));
  }

  /// Exports all non-deleted items under [destinationDir] safely:
  /// - Sanitizes every folder/file name against path traversal & illegal chars.
  /// - Verifies every resolved target path stays strictly inside [destinationDir].
  /// - Deduplicates colliding names deterministically (`name (2).ext`).
  /// - Streams blob copies so large files do not exhaust memory.
  Future<VaultExportResult> exportToDirectory(Directory destinationDir) async {
    if (!await destinationDir.exists()) {
      await destinationDir.create(recursive: true);
    }
    final canonicalRoot = await destinationDir.resolveSymbolicLinks();

    final allItems = await db.vaultDao.getAllItems(includeDeleted: false);
    final byId = {for (final item in allItems) item.id: item};
    final byParent = <String?, List<VaultItem>>{};

    for (final item in allItems) {
      final parent = item.parentId;
      // Place orphaned items whose parent is missing/deleted at root safely.
      final effectiveParent = (parent != null && byId.containsKey(parent))
          ? parent
          : null;
      byParent.putIfAbsent(effectiveParent, () => []).add(item);
    }

    var foldersCreated = 0;
    var notesExported = 0;
    var filesExported = 0;
    var skippedMissingBlobs = 0;
    final visited = <String>{};

    Future<void> exportChildren(String? parentId, String currentDirPath) async {
      final children = List<VaultItem>.from(byParent[parentId] ?? const [])
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      final usedNames = <String>{};

      for (final item in children) {
        if (!visited.add(item.id)) continue; // Cycle safety.

        if (item.type == ItemType.folder) {
          final safeBase = sanitizeDisplayName(item.name);
          final uniqueName = _dedupeName(safeBase, usedNames, isFolder: true);
          final targetPath = _resolveContainedPath(
            canonicalRoot,
            p.join(currentDirPath, uniqueName),
          );
          final dir = Directory(targetPath);
          if (!await dir.exists()) {
            await dir.create(recursive: true);
          }
          foldersCreated++;
          await exportChildren(item.id, dir.path);
        } else {
          final rawName = item.type == ItemType.note
              ? ensureMarkdownExtension(item.name)
              : sanitizeDisplayName(item.name);
          final uniqueName = _dedupeName(rawName, usedNames, isFolder: false);
          final targetPath = _resolveContainedPath(
            canonicalRoot,
            p.join(currentDirPath, uniqueName),
          );
          final destFile = File(targetPath);

          final hash = item.blobHash;
          if (hash == null || hash.isEmpty) {
            if (item.type == ItemType.note) {
              await destFile.writeAsString('', flush: true);
              notesExported++;
            } else {
              skippedMissingBlobs++;
            }
            continue;
          }

          if (!await blobStorage.blobExists(hash)) {
            skippedMissingBlobs++;
            continue;
          }

          await _streamCopy(blobStorage.getBlobFile(hash), destFile);
          if (item.type == ItemType.note) {
            notesExported++;
            // If this Notion page has nested sub-pages/files, export them into
            // a companion directory named after the page stem.
            if (byParent.containsKey(item.id)) {
              final dot = uniqueName.lastIndexOf('.');
              final stem = dot > 0 ? uniqueName.substring(0, dot) : uniqueName;
              final childDirPath = _resolveContainedPath(
                canonicalRoot,
                p.join(currentDirPath, stem),
              );
              final childDir = Directory(childDirPath);
              if (!await childDir.exists()) {
                await childDir.create(recursive: true);
              }
              await exportChildren(item.id, childDir.path);
            }
          } else {
            filesExported++;
          }
        }
      }
    }

    await exportChildren(null, canonicalRoot);

    return VaultExportResult(
      destinationDir: Directory(canonicalRoot),
      foldersCreated: foldersCreated,
      notesExported: notesExported,
      filesExported: filesExported,
      skippedMissingBlobs: skippedMissingBlobs,
    );
  }

  String _resolveContainedPath(String canonicalRoot, String candidatePath) {
    final normalized = p.normalize(p.absolute(candidatePath));
    if (!p.isWithin(canonicalRoot, normalized)) {
      throw ArgumentError(
        'Refusing to write export path outside destination root: $normalized',
      );
    }
    return normalized;
  }

  String _dedupeName(
    String name,
    Set<String> usedLowerNames, {
    required bool isFolder,
  }) {
    var candidate = name;
    var counter = 2;
    while (!usedLowerNames.add(candidate.toLowerCase())) {
      if (isFolder) {
        candidate = '$name ($counter)';
      } else {
        final dot = name.lastIndexOf('.');
        if (dot > 0 && dot < name.length - 1) {
          candidate =
              '${name.substring(0, dot)} ($counter)${name.substring(dot)}';
        } else {
          candidate = '$name ($counter)';
        }
      }
      counter++;
    }
    return candidate;
  }

  Future<void> _streamCopy(File source, File destination) async {
    final sink = destination.openWrite();
    try {
      await sink.addStream(source.openRead());
      await sink.flush();
      await sink.close();
    } catch (_) {
      try {
        await sink.close();
      } catch (_) {}
      if (await destination.exists()) {
        try {
          await destination.delete();
        } catch (_) {}
      }
      rethrow;
    }
  }
}
