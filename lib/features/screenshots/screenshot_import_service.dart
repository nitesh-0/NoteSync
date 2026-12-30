import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import '../../core/constants.dart';
import '../../core/storage/app_database.dart';
import '../../core/storage/blob_storage.dart';
import '../../core/utils/file_utils.dart';

class ScreenshotSecurityException implements Exception {
  final String message;
  ScreenshotSecurityException(this.message);

  @override
  String toString() => 'ScreenshotSecurityException: $message';
}

class InvalidScreenshotException implements Exception {
  final String message;
  InvalidScreenshotException(this.message);

  @override
  String toString() => 'InvalidScreenshotException: $message';
}

/// Manages Ubuntu ephemeral screenshots in `/tmp/ephemeral_screenshots/` and
/// secure promotion into either `~/Pictures/Screenshots/` (permanent) or the
/// LocalVault `/Screenshots` folder (`sync_scope = 'both'`).
class ScreenshotImportService {
  static const String defaultTempDirPath = '/tmp/ephemeral_screenshots';
  static const String vaultFolderName = 'Screenshots';
  static const int maxScreenshotBytes = 50 * 1024 * 1024; // 50 MiB
  static const List<int> _pngMagicBytes = [
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  ];

  final AppDatabase db;
  final BlobStorage blobStorage;
  final Directory tempScreenshotsDir;
  final Directory permanentScreenshotsDir;

  ScreenshotImportService({
    required this.db,
    required this.blobStorage,
    Directory? tempScreenshotsDir,
    Directory? permanentScreenshotsDir,
  })  : tempScreenshotsDir =
            tempScreenshotsDir ?? Directory(defaultTempDirPath),
        permanentScreenshotsDir = permanentScreenshotsDir ??
            Directory(
              p.join(
                Platform.environment['HOME'] ?? '/tmp',
                'Pictures',
                'Screenshots',
              ),
            );

  /// Lists regular image files currently inside [tempScreenshotsDir], newest first.
  Future<List<File>> listTempScreenshots() async {
    if (!await tempScreenshotsDir.exists()) return const [];
    final files = <({File file, DateTime modified})>[];

    await for (final entity in tempScreenshotsDir.list(followLinks: false)) {
      if (entity is! File) continue;
      final lower = entity.path.toLowerCase();
      if (!lower.endsWith('.png') &&
          !lower.endsWith('.jpg') &&
          !lower.endsWith('.jpeg') &&
          !lower.endsWith('.webp')) {
        continue;
      }
      final stat = await entity.stat();
      files.add((file: entity, modified: stat.modified));
    }

    files.sort((a, b) => b.modified.compareTo(a.modified));
    return files.map((e) => e.file).toList();
  }

  /// Validates that [rawPath] resolves strictly inside [tempScreenshotsDir]
  /// (after resolving symlinks), is a regular file, is within size limits, and
  /// begins with valid PNG magic bytes.
  Future<File> validateTempScreenshotPath(String rawPath) async {
    if (rawPath.trim().isEmpty) {
      throw InvalidScreenshotException('Screenshot path is empty.');
    }
    if (!await tempScreenshotsDir.exists()) {
      throw ScreenshotSecurityException(
        'Ephemeral screenshots directory does not exist.',
      );
    }

    final file = File(rawPath);
    if (!await file.exists()) {
      throw InvalidScreenshotException('Screenshot file does not exist.');
    }

    final canonicalRoot = await tempScreenshotsDir.resolveSymbolicLinks();
    final canonicalTarget = await file.resolveSymbolicLinks();

    if (!p.isWithin(canonicalRoot, canonicalTarget)) {
      throw ScreenshotSecurityException(
        'Refusing to import path outside ephemeral screenshots directory.',
      );
    }

    final lstat = await FileSystemEntity.type(rawPath, followLinks: false);
    if (lstat == FileSystemEntityType.link) {
      throw ScreenshotSecurityException('Symlinks are not allowed.');
    }

    final resolvedFile = File(canonicalTarget);
    final stat = await resolvedFile.stat();
    if (stat.type != FileSystemEntityType.file) {
      throw InvalidScreenshotException('Path is not a regular file.');
    }
    if (stat.size <= 0 || stat.size > maxScreenshotBytes) {
      throw InvalidScreenshotException(
        'Screenshot size (${stat.size} bytes) is out of allowed bounds.',
      );
    }

    final raf = await resolvedFile.open();
    final List<int> header;
    try {
      header = await raf.read(_pngMagicBytes.length);
    } finally {
      await raf.close();
    }

    if (header.length < _pngMagicBytes.length) {
      throw InvalidScreenshotException('File is not a valid PNG image.');
    }
    for (var i = 0; i < _pngMagicBytes.length; i++) {
      if (header[i] != _pngMagicBytes[i]) {
        throw InvalidScreenshotException('File header is not a valid PNG.');
      }
    }

    return resolvedFile;
  }

  /// Imports a validated ephemeral screenshot into LocalVault's `/Screenshots`
  /// folder with `sync_scope = 'both'`. Optionally deletes the temp copy after
  /// verified storage.
  Future<VaultItem> importScreenshotToVault(
    String rawPath, {
    bool deleteSourceAfterImport = true,
  }) async {
    final validatedFile = await validateTempScreenshotPath(rawPath);
    final displayName = sanitizeDisplayName(p.basename(validatedFile.path));
    final folder = await _getOrCreateScreenshotsFolder();
    final written = await blobStorage.writeStream(
      validatedFile.openRead(),
      maxBytes: maxScreenshotBytes,
    );

    final item = await db.vaultDao.createFile(
      name: displayName,
      blobHash: written.hash,
      sizeBytes: written.sizeBytes,
      parentId: folder.id,
      mimeType: 'image/png',
      syncScope: SyncScope.both,
    );

    if (deleteSourceAfterImport) {
      try {
        await validatedFile.delete();
      } catch (_) {}
    }

    return item;
  }

  /// Moves a temp screenshot permanently to `~/Pictures/Screenshots/` with
  /// collision-safe naming.
  Future<File> keepPermanently(File tempFile) async {
    final canonicalRoot = await tempScreenshotsDir.resolveSymbolicLinks();
    final canonicalTarget = await tempFile.resolveSymbolicLinks();
    if (!p.isWithin(canonicalRoot, canonicalTarget)) {
      throw ScreenshotSecurityException(
        'Refusing to move file outside ephemeral screenshots directory.',
      );
    }

    if (!await permanentScreenshotsDir.exists()) {
      await permanentScreenshotsDir.create(recursive: true);
    }

    final base = sanitizeDisplayName(p.basename(tempFile.path));
    var dest = File(p.join(permanentScreenshotsDir.path, base));
    var counter = 2;
    while (await dest.exists()) {
      final stem = p.basenameWithoutExtension(base);
      final ext = p.extension(base);
      dest = File(p.join(permanentScreenshotsDir.path, '${stem}_$counter$ext'));
      counter++;
    }

    try {
      return await tempFile.rename(dest.path);
    } on FileSystemException {
      // Cross-filesystem move (e.g., /tmp tmpfs -> /home ext4).
      final copied = await tempFile.copy(dest.path);
      await tempFile.delete();
      return copied;
    }
  }

  /// Immediately deletes a temp screenshot strictly inside [tempScreenshotsDir].
  Future<void> deleteTempScreenshot(File tempFile) async {
    final canonicalRoot = await tempScreenshotsDir.resolveSymbolicLinks();
    final canonicalTarget = await tempFile.resolveSymbolicLinks();
    if (!p.isWithin(canonicalRoot, canonicalTarget)) {
      throw ScreenshotSecurityException(
        'Refusing to delete file outside ephemeral screenshots directory.',
      );
    }
    if (await tempFile.exists()) {
      await tempFile.delete();
    }
  }

  Future<VaultItem> _getOrCreateScreenshotsFolder() async {
    final existing = await (db.select(db.items)
          ..where((t) =>
              t.parentId.isNull() &
              t.type.equals(ItemType.folder) &
              t.name.equals(vaultFolderName) &
              t.isDeleted.equals(0)))
        .getSingleOrNull();
    if (existing != null) return existing;
    return db.vaultDao.createFolder(
      name: vaultFolderName,
      syncScope: SyncScope.both,
    );
  }
}
