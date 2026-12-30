import 'dart:io';

import 'package:mime/mime.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../storage/app_database.dart';
import '../storage/blob_storage.dart';

/// Sanitizes a user-supplied or imported filename for display and safe temp
/// preview paths (never used as an internal storage key).
String sanitizeDisplayName(String raw) {
  final base = p.basename(raw.trim());
  final cleaned = base
      .replaceAll(RegExp(r'[\x00-\x1F\x7F/\\:*?"<>|]'), '_')
      .replaceAll('..', '_')
      .trim();
  if (cleaned.isEmpty || cleaned == '.' || cleaned == '_') {
    return 'Untitled';
  }
  return cleaned;
}

/// Strips `.md` / `.markdown` extension for clean Notion-style page titles
/// while leaving arbitrary file extensions (`.png`, `.pdf`, etc.) visible.
String displayPageTitle(String name, {bool isNote = false}) {
  if (!isNote) return name;
  final lower = name.toLowerCase();
  if (lower.endsWith('.markdown')) {
    return name.substring(0, name.length - 9);
  }
  if (lower.endsWith('.md')) {
    return name.substring(0, name.length - 3);
  }
  return name;
}

/// Ensures a note name ends with `.md` when user omits an extension.
String ensureMarkdownExtension(String rawName) {
  final cleaned = sanitizeDisplayName(rawName);
  final lower = cleaned.toLowerCase();
  if (lower.endsWith('.md') || lower.endsWith('.markdown') || lower.endsWith('.txt')) {
    return cleaned;
  }
  return '$cleaned.md';
}

String detectMimeType(String filename, {List<int>? headerBytes}) {
  return lookupMimeType(filename, headerBytes: headerBytes) ??
      'application/octet-stream';
}

bool isImageMimeType(String? mimeType) {
  return mimeType != null && mimeType.toLowerCase().startsWith('image/');
}

bool isPdfMimeType(String? mimeType) {
  return mimeType != null && mimeType.toLowerCase() == 'application/pdf';
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

String shortHash(String? hash, {int length = 12}) {
  if (hash == null || hash.isEmpty) return '—';
  if (hash.length <= length) return hash;
  return hash.substring(0, length);
}

/// Copies a content-addressed blob to an isolated temporary preview file with
/// a sanitized name so external viewers (`open_filex`) cannot mutate or corrupt
/// the immutable file in `blobs/`.
Future<File> prepareTempPreviewCopy(
  BlobStorage storage,
  VaultItem item, {
  Directory? tempRootOverride,
}) async {
  final hash = item.blobHash;
  if (hash == null || hash.isEmpty) {
    throw StateError('Item "${item.name}" has no stored blob.');
  }

  final sourceFile = storage.getBlobFile(hash);
  if (!await sourceFile.exists()) {
    throw FileSystemException(
      'Blob file not found in local storage.',
      sourceFile.path,
    );
  }

  final baseTemp = tempRootOverride ?? await getTemporaryDirectory();
  final previewDir = Directory(p.join(baseTemp.path, 'localvault_preview'));
  if (!await previewDir.exists()) {
    await previewDir.create(recursive: true);
  }

  final safeName = sanitizeDisplayName(item.name);
  final shortId = item.id.length > 8 ? item.id.substring(0, 8) : item.id;
  final previewFile = File(p.join(previewDir.path, '${shortId}_$safeName'));
  await sourceFile.copy(previewFile.path);
  return previewFile;
}

/// Formats a timestamp (epoch ms) into a compact human-readable string.
String formatUpdatedAt(int epochMs) {
  final dt = DateTime.fromMillisecondsSinceEpoch(epochMs).toLocal();
  final y = dt.year.toString().padLeft(4, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  final hh = dt.hour.toString().padLeft(2, '0');
  final mm = dt.minute.toString().padLeft(2, '0');
  return '$y-$m-$d $hh:$mm';
}
