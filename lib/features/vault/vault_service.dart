import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import '../../core/storage/app_database.dart';
import '../../core/storage/blob_storage.dart';
import '../../core/utils/file_utils.dart';

/// Encapsulates offline vault mutations tying together `VaultDao` and `BlobStorage`.
class VaultService {
  final VaultDao dao;
  final BlobStorage blobStorage;

  VaultService({
    required this.dao,
    required this.blobStorage,
  });

  Future<VaultItem> createFolder({
    required String name,
    String? parentId,
  }) {
    return dao.createFolder(
      name: sanitizeDisplayName(name),
      parentId: parentId,
    );
  }

  Future<VaultItem> createNote({
    required String name,
    String? parentId,
    String initialContent = '',
  }) async {
    final normalizedName = ensureMarkdownExtension(name);
    final bytes = Uint8List.fromList(utf8.encode(initialContent));
    final result = await blobStorage.writeBytes(bytes);
    return dao.createNote(
      name: normalizedName,
      parentId: parentId,
      blobHash: result.hash,
      sizeBytes: result.sizeBytes,
      mimeType: 'text/markdown',
    );
  }

  /// Returns the persistent root Home page (creating it on first open so Home
  /// is the single top-level root page in LocalVault). Also adopts any legacy
  /// root-level pages/files (excluding `/Screenshots`) under `Home` so nothing
  /// floats outside the Home hierarchy.
  Future<VaultItem> ensureHomePage() async {
    VaultItem? home;
    final existingId = await dao.getSetting('home_page_id');
    if (existingId != null && existingId.isNotEmpty) {
      final item = await dao.getItemById(existingId);
      if (item != null && item.isDeleted == 0) {
        home = item;
      }
    }

    if (home == null) {
      final bytes = Uint8List.fromList(const []);
      final result = await blobStorage.writeBytes(bytes);
      home = await dao.createNote(
        name: 'Home',
        parentId: null,
        blobHash: result.hash,
        sizeBytes: result.sizeBytes,
        mimeType: 'text/plain',
      );
      await dao.setSetting('home_page_id', home.id);
    }

    // Ensure every other root-level page/file starts inside Home.
    final rootItems = await dao.getChildren(null);
    for (final item in rootItems) {
      if (item.id == home.id) continue;
      if (item.type == 'folder' && item.name == 'Screenshots') continue;
      await dao.moveItem(item.id, home.id);
    }

    return home;
  }

  /// Creates a clean free-text page immediately (no modal prompt) for Notion-
  /// style inline title editing. Stored as plain UTF-8 in `BlobStorage`.
  Future<VaultItem> createUntitledPage({String? parentId}) async {
    final bytes = Uint8List.fromList(const []);
    final result = await blobStorage.writeBytes(bytes);
    return dao.createNote(
      name: 'Untitled',
      parentId: parentId,
      blobHash: result.hash,
      sizeBytes: result.sizeBytes,
      mimeType: 'text/plain',
    );
  }

  /// Creates a clean folder immediately (no modal prompt).
  Future<VaultItem> createUntitledFolder({String? parentId}) {
    return dao.createFolder(
      name: 'Untitled Folder',
      parentId: parentId,
    );
  }

  Future<VaultItem> saveNoteContent({
    required String itemId,
    required String content,
  }) async {
    final bytes = Uint8List.fromList(utf8.encode(content));
    final result = await blobStorage.writeBytes(bytes);
    return dao.updateItemBlob(
      id: itemId,
      blobHash: result.hash,
      sizeBytes: result.sizeBytes,
      mimeType: 'text/markdown',
    );
  }

  Future<String> loadNoteContent(VaultItem item) async {
    final hash = item.blobHash;
    if (hash == null || hash.isEmpty) return '';
    return blobStorage.readBlobText(hash);
  }

  Future<VaultItem> renameItem(String id, String newName) {
    return dao.renameItem(id, sanitizeDisplayName(newName));
  }

  Future<VaultItem> moveItem(String id, String? newParentId) {
    return dao.moveItem(id, newParentId);
  }
}

/// Imports arbitrary OS files/images into content-addressed `BlobStorage` and
/// registers a `type = 'file'` record inside `VaultDao`.
class FileImportService {
  final VaultDao dao;
  final BlobStorage blobStorage;

  FileImportService({
    required this.dao,
    required this.blobStorage,
  });

  /// Opens the native OS file picker and imports the chosen file (or image)
  /// under [parentId]. Returns `null` if the user cancels.
  Future<VaultItem?> pickAndImportFile({
    String? parentId,
    FileType type = FileType.any,
    String dialogTitle = 'Import File into LocalVault',
  }) async {
    final picked = await FilePicker.pickFile(
      dialogTitle: dialogTitle,
      type: type,
    );
    if (picked == null) return null;

    final path = picked.path;
    if (path != null && path.isNotEmpty) {
      return importFromPath(
        filePath: path,
        displayName: picked.name,
        parentId: parentId,
      );
    }

    final bytes = await picked.readAsBytes();
    return importFromBytes(
      bytes: bytes,
      displayName: picked.name,
      parentId: parentId,
    );
  }

  /// Opens the OS file picker filtered to images.
  Future<VaultItem?> pickAndImportImage({String? parentId}) {
    return pickAndImportFile(
      parentId: parentId,
      type: FileType.image,
      dialogTitle: 'Import Image',
    );
  }

  Future<VaultItem> importFromPath({
    required String filePath,
    String? displayName,
    String? parentId,
    String? mimeTypeOverride,
  }) async {
    final sourceFile = File(filePath);
    if (!await sourceFile.exists()) {
      throw FileSystemException('Selected file does not exist.', filePath);
    }

    final cleanName = sanitizeDisplayName(displayName ?? sourceFile.uri.pathSegments.last);
    final headerBytes = await _readHeaderBytes(sourceFile);
    final mimeType = mimeTypeOverride ??
        detectMimeType(cleanName, headerBytes: headerBytes);

    final result = await blobStorage.writeStream(sourceFile.openRead());
    return dao.createFile(
      name: cleanName,
      blobHash: result.hash,
      sizeBytes: result.sizeBytes,
      parentId: parentId,
      mimeType: mimeType,
    );
  }

  Future<VaultItem> importFromBytes({
    required Uint8List bytes,
    required String displayName,
    String? parentId,
    String? mimeTypeOverride,
  }) async {
    final cleanName = sanitizeDisplayName(displayName);
    final header = bytes.length > 32 ? bytes.sublist(0, 32) : bytes;
    final mimeType =
        mimeTypeOverride ?? detectMimeType(cleanName, headerBytes: header);

    final result = await blobStorage.writeBytes(bytes);
    return dao.createFile(
      name: cleanName,
      blobHash: result.hash,
      sizeBytes: result.sizeBytes,
      parentId: parentId,
      mimeType: mimeType,
    );
  }

  Future<List<int>> _readHeaderBytes(File file) async {
    try {
      final raf = await file.open();
      try {
        return await raf.read(32);
      } finally {
        await raf.close();
      }
    } catch (_) {
      return const [];
    }
  }
}
