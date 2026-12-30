import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../constants.dart';

typedef BlobWriteResult = ({String hash, int sizeBytes});
typedef BlobStorageStats = ({int blobCount, int totalBytes});

class InvalidBlobHashException implements Exception {
  final String hash;
  InvalidBlobHashException(this.hash);

  @override
  String toString() =>
      'InvalidBlobHashException: "$hash" is not a valid 64-character lowercase SHA-256 hex digest.';
}

class BlobHashMismatchException implements Exception {
  final String expectedHash;
  final String actualHash;
  BlobHashMismatchException({
    required this.expectedHash,
    required this.actualHash,
  });

  @override
  String toString() =>
      'BlobHashMismatchException: expected $expectedHash but got $actualHash.';
}

class BlobTooLargeException implements Exception {
  final int maxBytes;
  final int receivedBytes;
  BlobTooLargeException({
    required this.maxBytes,
    required this.receivedBytes,
  });

  @override
  String toString() =>
      'BlobTooLargeException: received $receivedBytes bytes (max $maxBytes).';
}

class _DigestCaptureSink implements Sink<Digest> {
  Digest? digest;

  @override
  void add(Digest data) {
    digest = data;
  }

  @override
  void close() {}
}

/// Manages content-addressed blobs under `<rootDir>/blobs/<sha256_hex>` with
/// atomic staging under `<rootDir>/staging/<uuid>.part`.
///
/// Both `staging/` and `blobs/` share the same parent directory so renames
/// stay atomic on the same filesystem.
class BlobStorage {
  final Directory rootDir;
  final Directory blobsDir;
  final Directory stagingDir;
  final Directory certsDir;
  final Uuid _uuid;

  BlobStorage({
    required this.rootDir,
    Uuid? uuid,
  })  : blobsDir = Directory(p.join(rootDir.path, AppConstants.blobsDirName)),
        stagingDir =
            Directory(p.join(rootDir.path, AppConstants.stagingDirName)),
        certsDir = Directory(p.join(rootDir.path, AppConstants.certsDirName)),
        _uuid = uuid ?? const Uuid();

  /// Ensures storage directories exist with private permissions on Linux
  /// and removes any stale `.part` files left by interrupted transfers.
  Future<int> init() async {
    for (final dir in [rootDir, blobsDir, stagingDir, certsDir]) {
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      await _restrictDirectoryPermissions(dir);
    }
    return cleanupStaging();
  }

  /// Validates that [hash] is strictly a 64-character lowercase SHA-256 hex
  /// string to prevent path traversal and inconsistent casing.
  static void validateHash(String hash) {
    if (!AppConstants.sha256HexPattern.hasMatch(hash)) {
      throw InvalidBlobHashException(hash);
    }
  }

  File getBlobFile(String hash) {
    validateHash(hash);
    final canonicalBlobs = p.normalize(p.absolute(blobsDir.path));
    final filePath = p.normalize(p.join(canonicalBlobs, hash));
    if (p.dirname(filePath) != canonicalBlobs) {
      throw InvalidBlobHashException(hash);
    }
    return File(filePath);
  }

  File createStagingFile() {
    final fileName = '${_uuid.v4()}.part';
    return File(p.join(stagingDir.path, fileName));
  }

  Future<bool> blobExists(String hash) async {
    final file = getBlobFile(hash);
    return file.exists();
  }

  /// Writes [bytes] to a staging `.part` file, computes SHA-256, and atomically
  /// promotes to `blobs/<hash>` (deduplicating if already present).
  Future<BlobWriteResult> writeBytes(
    Uint8List bytes, {
    int? maxBytes = AppConstants.maxBlobSizeBytes,
  }) async {
    if (maxBytes != null && bytes.length > maxBytes) {
      throw BlobTooLargeException(
        maxBytes: maxBytes,
        receivedBytes: bytes.length,
      );
    }

    await _ensureDirsExist();
    final hash = sha256.convert(bytes).toString();
    final targetFile = getBlobFile(hash);
    if (await targetFile.exists()) {
      return (hash: hash, sizeBytes: bytes.length);
    }

    final partFile = createStagingFile();
    try {
      await partFile.writeAsBytes(bytes, flush: true);
      return await _promoteFile(partFile, targetFile, hash, bytes.length);
    } catch (_) {
      await _safeDelete(partFile);
      rethrow;
    }
  }

  /// Streams [stream] to a staging `.part` file while incrementally computing
  /// SHA-256, then atomically promotes to `blobs/<hash>`.
  Future<BlobWriteResult> writeStream(
    Stream<List<int>> stream, {
    int? maxBytes = AppConstants.maxBlobSizeBytes,
  }) async {
    await _ensureDirsExist();
    final partFile = createStagingFile();
    final sink = partFile.openWrite();
    final digestCapture = _DigestCaptureSink();
    final hashSink = sha256.startChunkedConversion(digestCapture);
    var sizeBytes = 0;
    var sinkClosed = false;

    try {
      await for (final chunk in stream) {
        sizeBytes += chunk.length;
        if (maxBytes != null && sizeBytes > maxBytes) {
          throw BlobTooLargeException(
            maxBytes: maxBytes,
            receivedBytes: sizeBytes,
          );
        }
        hashSink.add(chunk);
        sink.add(chunk);
      }
      hashSink.close();
      await sink.flush();
      await sink.close();
      sinkClosed = true;

      final digest = digestCapture.digest;
      if (digest == null) {
        throw StateError('SHA-256 digest was not produced.');
      }
      final hash = digest.toString();
      final targetFile = getBlobFile(hash);
      return await _promoteFile(partFile, targetFile, hash, sizeBytes);
    } catch (_) {
      if (!sinkClosed) {
        try {
          await sink.close();
        } catch (_) {}
      }
      await _safeDelete(partFile);
      rethrow;
    }
  }

  /// Computes the SHA-256 of [partFile] (streaming). If it mismatches
  /// [expectedHash], deletes [partFile] and throws [BlobHashMismatchException].
  /// Otherwise atomically promotes it into `blobs/<expectedHash>`.
  Future<BlobWriteResult> verifyAndPromotePart(
    File partFile,
    String expectedHash,
  ) async {
    _assertInsideStagingDir(partFile);
    try {
      validateHash(expectedHash);
    } catch (_) {
      await _safeDelete(partFile);
      rethrow;
    }

    final digestCapture = _DigestCaptureSink();
    final hashSink = sha256.startChunkedConversion(digestCapture);
    var sizeBytes = 0;

    try {
      await for (final chunk in partFile.openRead()) {
        sizeBytes += chunk.length;
        hashSink.add(chunk);
      }
      hashSink.close();
    } catch (_) {
      await _safeDelete(partFile);
      rethrow;
    }

    final actualHash = digestCapture.digest?.toString() ?? '';
    if (actualHash != expectedHash) {
      await _safeDelete(partFile);
      throw BlobHashMismatchException(
        expectedHash: expectedHash,
        actualHash: actualHash,
      );
    }

    final targetFile = getBlobFile(expectedHash);
    return _promoteFile(partFile, targetFile, expectedHash, sizeBytes);
  }

  Future<Uint8List> readBlob(String hash) async {
    final file = getBlobFile(hash);
    return file.readAsBytes();
  }

  Future<String> readBlobText(String hash) async {
    final bytes = await readBlob(hash);
    return utf8.decode(bytes);
  }

  Stream<List<int>> readBlobStream(String hash) {
    final file = getBlobFile(hash);
    return file.openRead();
  }

  /// Deletes any file in `blobs/` whose SHA-256 name is not in [activeHashes].
  /// Returns the number of blobs removed.
  Future<int> garbageCollectUnreferencedBlobs(Set<String> activeHashes) async {
    if (!await blobsDir.exists()) return 0;

    var removedCount = 0;
    await for (final entity in blobsDir.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (!activeHashes.contains(name)) {
        await _safeDelete(entity);
        removedCount++;
      }
    }
    return removedCount;
  }

  /// Removes leftover `.part` files inside `staging/`.
  Future<int> cleanupStaging() async {
    if (!await stagingDir.exists()) return 0;

    var removedCount = 0;
    await for (final entity in stagingDir.list(followLinks: false)) {
      if (entity is File && entity.path.endsWith('.part')) {
        await _safeDelete(entity);
        removedCount++;
      }
    }
    return removedCount;
  }

  Future<BlobStorageStats> computeStats() async {
    if (!await blobsDir.exists()) {
      return (blobCount: 0, totalBytes: 0);
    }

    var count = 0;
    var totalBytes = 0;
    await for (final entity in blobsDir.list(followLinks: false)) {
      if (entity is! File) continue;
      final stat = await entity.stat();
      count++;
      totalBytes += stat.size;
    }
    return (blobCount: count, totalBytes: totalBytes);
  }

  Future<BlobWriteResult> _promoteFile(
    File partFile,
    File targetFile,
    String hash,
    int sizeBytes,
  ) async {
    if (await targetFile.exists()) {
      await _safeDelete(partFile);
      return (hash: hash, sizeBytes: sizeBytes);
    }
    await partFile.rename(targetFile.path);
    return (hash: hash, sizeBytes: sizeBytes);
  }

  void _assertInsideStagingDir(File file) {
    final canonicalStaging = p.normalize(p.absolute(stagingDir.path));
    final canonicalFile = p.normalize(p.absolute(file.path));
    if (!p.isWithin(canonicalStaging, canonicalFile)) {
      throw ArgumentError(
        'Part file "$canonicalFile" must reside inside staging directory "$canonicalStaging".',
      );
    }
  }

  Future<void> _ensureDirsExist() async {
    if (!await blobsDir.exists()) {
      await blobsDir.create(recursive: true);
    }
    if (!await stagingDir.exists()) {
      await stagingDir.create(recursive: true);
    }
  }

  Future<void> _safeDelete(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Best-effort cleanup of temp/unreferenced files.
    }
  }

  Future<void> _restrictDirectoryPermissions(Directory dir) async {
    if (!Platform.isLinux && !Platform.isMacOS) return;
    try {
      await Process.run('chmod', ['700', dir.path]);
    } catch (_) {
      // Non-fatal if chmod is unavailable.
    }
  }
}
