import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

import '../../core/constants.dart';
import '../../core/storage/app_database.dart';
import '../../core/storage/blob_storage.dart';
import '../../core/utils/file_utils.dart';

/// Encapsulates offline vault mutations tying together `VaultDao` and `BlobStorage`.
/// Deterministically picks the winning root `Home` note when multiple `Home`
/// pages exist (e.g. after pairing two older installs created with random IDs).
/// Prefers non-empty content, then higher `version`, then canonical ID, then ID.
VaultItem? pickPreferredHome(Iterable<VaultItem> items) {
  final rootHomes = items
      .where(
        (item) =>
            item.isDeleted == 0 &&
            item.parentId == null &&
            item.type == ItemType.note &&
            item.name == 'Home',
      )
      .toList();
  if (rootHomes.isEmpty) return null;
  rootHomes.sort((a, b) {
    final aHasData = a.sizeBytes > 0 ? 1 : 0;
    final bHasData = b.sizeBytes > 0 ? 1 : 0;
    if (aHasData != bHasData) return bHasData.compareTo(aHasData);
    if (a.version != b.version) return b.version.compareTo(a.version);
    final aCanonical = a.id == kCanonicalHomePageId ? 1 : 0;
    final bCanonical = b.id == kCanonicalHomePageId ? 1 : 0;
    if (aCanonical != bCanonical) return bCanonical.compareTo(aCanonical);
    return a.id.compareTo(b.id);
  });
  return rootHomes.first;
}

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
  /// is the single top-level root page in LocalVault).
  ///
  /// Sync-safe and cycle-safe:
  /// - If multiple `Home` root notes exist after pairing two devices, picks a
  ///   single deterministic root `Home` note and never moves another `Home`
  ///   page into a cycle.
  /// - Never throws out of startup if adopting a legacy orphan would conflict
  ///   with an existing parent hierarchy.
  Future<VaultItem> ensureHomePage() async {
    VaultItem? home;
    final existingId = await dao.getSetting('home_page_id');
    if (existingId != null && existingId.isNotEmpty) {
      final item = await dao.getItemById(existingId);
      if (item != null && item.isDeleted == 0 && item.type == 'note') {
        home = item;
      }
    }

    final rootItems = await dao.getChildren(null);

    // If multiple root `Home` notes exist (e.g. legacy devices with random IDs)
    // or our pointer was nested under another page, pick the deterministic
    // winning root `Home` note (preferring the one with actual content).
    final preferredRootHome = pickPreferredHome(rootItems);
    if (preferredRootHome != null &&
        (home == null ||
            home.parentId != null ||
            home.id != preferredRootHome.id)) {
      home = preferredRootHome;
      await dao.setSetting('home_page_id', home.id);
    }

    if (home == null) {
      final bytes = Uint8List.fromList(const []);
      final result = await blobStorage.writeBytes(bytes);
      // Use the shared canonical ID and `lastSyncedVersion: 1` so two fresh
      // installs edit the exact same `Home` record with zero conflict copy.
      final existingCanonical = await dao.getItemById(kCanonicalHomePageId);
      if (existingCanonical != null &&
          existingCanonical.isDeleted == 0 &&
          existingCanonical.type == ItemType.note) {
        home = existingCanonical;
      } else {
        home = await dao.createNote(
          name: 'Home',
          idOverride:
              existingCanonical == null ? kCanonicalHomePageId : null,
          parentId: null,
          blobHash: result.hash,
          sizeBytes: result.sizeBytes,
          mimeType: 'text/plain',
          lastSyncedVersion: existingCanonical == null ? 1 : 0,
        );
      }
      await dao.setSetting('home_page_id', home.id);
    }

    // Adopt any legacy non-Home root items (excluding `/Screenshots`) under
    // Home without ever creating a cycle or failing startup.
    final currentHome = home;
    final homeSubtree = await dao.getSubtreeIds(
      currentHome.id,
      includeDeleted: true,
    );
    final homeAncestors = <String>{currentHome.id};
    String? cursor = currentHome.parentId;
    while (cursor != null && homeAncestors.add(cursor)) {
      final parent = await dao.getItemById(cursor);
      cursor = parent?.parentId;
    }

    for (final item in rootItems) {
      if (item.id == currentHome.id) continue;
      if (item.type == 'folder' && item.name == 'Screenshots') continue;
      // Never nest another synced root Home page or an ancestor of Home.
      if (item.type == 'note' && item.name == 'Home') continue;
      if (homeAncestors.contains(item.id) || homeSubtree.contains(item.id)) {
        continue;
      }
      try {
        await dao.moveItem(item.id, currentHome.id);
      } catch (_) {
        // Ignore non-fatal hierarchy conflicts during startup recovery.
      }
    }

    return currentHome;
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
    String dialogTitle = 'Import File into NoteSync',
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
