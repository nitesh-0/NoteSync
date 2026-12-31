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

/// Manages Linux-only ephemeral screenshots inside a private RAM-backed buffer
/// (`$XDG_RUNTIME_DIR/localvault_temp_shots`, falling back to
/// `/tmp/ephemeral_screenshots/`) that is automatically wiped on shutdown.
///
/// Saved vault copies are strictly PC-only (`sync_scope = 'laptop_only'`).
class ScreenshotImportService {
  static String resolveDefaultTempDirPath() {
    final xdgRuntime = Platform.environment['XDG_RUNTIME_DIR'];
    if (xdgRuntime != null && xdgRuntime.isNotEmpty) {
      return p.join(xdgRuntime, 'localvault_temp_shots');
    }
    return '/tmp/ephemeral_screenshots';
  }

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
            tempScreenshotsDir ?? Directory(resolveDefaultTempDirPath()),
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

  /// Ensures the private RAM-backed buffer directory exists (`0700`, never symlink).
  Future<Directory> ensureBufferDir() async {
    final type = await FileSystemEntity.type(
      tempScreenshotsDir.path,
      followLinks: false,
    );
    if (type == FileSystemEntityType.link) {
      throw ScreenshotSecurityException(
        'Refusing to use symlinked screenshot buffer directory.',
      );
    }
    if (!await tempScreenshotsDir.exists()) {
      await tempScreenshotsDir.create(recursive: true);
    }
    if (Platform.isLinux || Platform.isMacOS) {
      try {
        await Process.run('chmod', ['700', tempScreenshotsDir.path]);
      } catch (_) {}
    }
    return tempScreenshotsDir;
  }

  /// Reads a PNG screenshot directly from the Linux clipboard (Wayland
  /// `wl-paste` or X11 `xclip`) and stores it ONLY inside the private RAM-backed
  /// buffer directory. Returns `null` if no PNG image is in the clipboard.
  Future<File?> saveClipboardPngToBuffer() async {
    if (!Platform.isLinux) return null;
    final dir = await ensureBufferDir();

    ProcessResult? res;
    final isWayland = (Platform.environment['WAYLAND_DISPLAY'] ?? '').isNotEmpty ||
        Platform.environment['XDG_SESSION_TYPE'] == 'wayland';
    if (isWayland) {
      try {
        res = await Process.run(
          'wl-paste',
          ['--type', 'image/png'],
          stdoutEncoding: null,
        );
      } catch (_) {}
    }
    if (res == null || res.exitCode != 0) {
      try {
        res = await Process.run(
          'xclip',
          ['-selection', 'clipboard', '-t', 'image/png', '-o'],
          stdoutEncoding: null,
        );
      } catch (_) {}
    }

    if (res == null || res.exitCode != 0) return null;
    final rawOut = res.stdout;
    if (rawOut is! List<int> || rawOut.length < _pngMagicBytes.length) {
      return null;
    }
    if (rawOut.length > maxScreenshotBytes) {
      throw InvalidScreenshotException('Clipboard image exceeds 50 MiB limit.');
    }
    for (var i = 0; i < _pngMagicBytes.length; i++) {
      if (rawOut[i] != _pngMagicBytes[i]) return null;
    }

    final now = DateTime.now();
    final ts =
        '${now.year.toString().padLeft(4, '0')}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
    var dest = File(p.join(dir.path, 'shot_$ts.png'));
    var counter = 2;
    while (await dest.exists()) {
      dest = File(p.join(dir.path, 'shot_${ts}_$counter.png'));
      counter++;
    }
    await dest.writeAsBytes(rawOut, flush: true);
    try {
      await Process.run('chmod', ['600', dest.path]);
    } catch (_) {}
    return dest;
  }

  /// Imports a validated ephemeral screenshot into LocalVault's `/Screenshots`
  /// folder as PC-only (`sync_scope = 'laptop_only'`). Optionally deletes the
  /// temp copy after verified storage.
  Future<VaultItem> importScreenshotToVault(
    String rawPath, {
    bool deleteSourceAfterImport = true,
    String syncScope = SyncScope.laptopOnly,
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
      syncScope: syncScope,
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

  /// Copies a validated temp screenshot image directly to the OS clipboard so
  /// the user can paste it into any app anytime.
  Future<bool> copyScreenshotToClipboard(File tempFile) async {
    if (!Platform.isLinux) return false;
    final validated = await validateTempScreenshotPath(tempFile.path);
    final isWayland = (Platform.environment['WAYLAND_DISPLAY'] ?? '').isNotEmpty ||
        Platform.environment['XDG_SESSION_TYPE'] == 'wayland';
    final cmd = isWayland
        ? 'wl-copy --type image/png < "\$1"'
        : 'xclip -selection clipboard -t image/png -i "\$1"';
    final res = await Process.run('sh', ['-c', cmd, 'sh', validated.path]);
    return res.exitCode == 0;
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
      syncScope: SyncScope.laptopOnly,
    );
  }
}
