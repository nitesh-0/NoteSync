import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';

import '../../core/constants.dart';
import '../../core/storage/app_database.dart';
import '../../core/storage/blob_storage.dart';
import '../../core/utils/file_utils.dart';
import 'vault_service.dart';

/// Overridden at startup in `main.dart` (and in tests with in-memory DB).
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  throw UnimplementedError('appDatabaseProvider must be overridden.');
});

/// Overridden at startup in `main.dart` (and in tests with a temp directory).
final blobStorageProvider = Provider<BlobStorage>((ref) {
  throw UnimplementedError('blobStorageProvider must be overridden.');
});

final vaultDaoProvider = Provider<VaultDao>((ref) {
  return ref.watch(appDatabaseProvider).vaultDao;
});

final vaultServiceProvider = Provider<VaultService>((ref) {
  return VaultService(
    dao: ref.watch(vaultDaoProvider),
    blobStorage: ref.watch(blobStorageProvider),
  );
});

final fileImportServiceProvider = Provider<FileImportService>((ref) {
  return FileImportService(
    dao: ref.watch(vaultDaoProvider),
    blobStorage: ref.watch(blobStorageProvider),
  );
});

/// Stubbed sync trigger in Phase 2; wired to SyncClient in Phase 5.
final syncCallbackProvider = Provider<Future<String> Function()>((ref) {
  return () async {
    final enabled = await ref.read(vaultDaoProvider).isSyncEnabled();
    if (!enabled) {
      return 'Sync is paused. Turn on the sync toggle to enable syncing.';
    }
    return 'Sync engine will be connected in Phase 5.';
  };
});

final openExternalCallbackProvider =
    Provider<Future<String?> Function(VaultItem item)>((ref) {
  return (item) async {
    final storage = ref.read(blobStorageProvider);
    final tempFile = await prepareTempPreviewCopy(storage, item);
    final result = await OpenFilex.open(
      tempFile.path,
      type: item.mimeType,
    );
    if (result.type == ResultType.done) return null;
    return result.message.isNotEmpty
        ? result.message
        : 'Could not open file externally.';
  };
});

final syncEnabledProvider = StreamProvider<bool>((ref) {
  return ref.watch(vaultDaoProvider).watchSyncEnabled();
});

final deviceRoleProvider = FutureProvider<String>((ref) {
  return ref.watch(vaultDaoProvider).getDeviceRole();
});

/// Ensures the persistent editable Home page exists and exposes it reactively.
final homePageIdProvider = FutureProvider<String>((ref) async {
  final home = await ref.watch(vaultServiceProvider).ensureHomePage();
  return home.id;
});

/// Reactive list of all non-deleted items in the vault.
final allItemsProvider = StreamProvider<List<VaultItem>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final query = db.select(db.items)..where((t) => t.isDeleted.equals(0));
  return query.watch().map((rows) {
    final sorted = List<VaultItem>.from(rows);
    sorted.sort((a, b) {
      final aIsFolder = a.type == 'folder';
      final bIsFolder = b.type == 'folder';
      if (aIsFolder != bIsFolder) return aIsFolder ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return sorted;
  });
});

class SelectedFolderIdNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String? folderId) => state = folderId;
}

final selectedFolderIdProvider =
    NotifierProvider<SelectedFolderIdNotifier, String?>(
  SelectedFolderIdNotifier.new,
);

class SelectedItemIdNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String? itemId) => state = itemId;
}

final selectedItemIdProvider =
    NotifierProvider<SelectedItemIdNotifier, String?>(
  SelectedItemIdNotifier.new,
);

class ExpandedFoldersNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() => <String>{};

  void toggle(String folderId) {
    if (state.contains(folderId)) {
      final next = Set<String>.from(state)..remove(folderId);
      state = next;
    } else {
      state = {...state, folderId};
    }
  }

  void expand(String folderId) {
    if (!state.contains(folderId)) {
      state = {...state, folderId};
    }
  }
}

final expandedFoldersProvider =
    NotifierProvider<ExpandedFoldersNotifier, Set<String>>(
  ExpandedFoldersNotifier.new,
);

class SidebarVisibleNotifier extends Notifier<bool> {
  @override
  bool build() => true;

  void toggle() => state = !state;
  void setVisible(bool visible) => state = visible;
}

final sidebarVisibleProvider = NotifierProvider<SidebarVisibleNotifier, bool>(
  SidebarVisibleNotifier.new,
);

/// Overridden at startup in `main.dart` with the persisted theme preference.
final initialThemeModeProvider = Provider<ThemeMode>((ref) => ThemeMode.light);

/// Light / dark theme toggle persisted to `app_settings`.
class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ref.watch(initialThemeModeProvider);

  void toggle() {
    setMode(state == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark);
  }

  void setMode(ThemeMode mode) {
    state = mode;
    try {
      unawaited(
        ref
            .read(vaultDaoProvider)
            .setSetting(
              SettingKey.themeMode,
              mode == ThemeMode.dark ? 'dark' : 'light',
            )
            .catchError((_) {}),
      );
    } catch (_) {
      // Safe fallback in isolated widget tests without overridden DB.
    }
  }
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(
  ThemeModeNotifier.new,
);

/// Tracks a freshly created page or folder ID whose big inline H1 title should
/// receive keyboard focus automatically on first render (Notion style).
class AutoFocusTitleNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void request(String? itemId) => state = itemId;
  void clearIfMatches(String itemId) {
    if (state == itemId) state = null;
  }
}

final autoFocusTitleItemIdProvider =
    NotifierProvider<AutoFocusTitleNotifier, String?>(
  AutoFocusTitleNotifier.new,
);

enum PageSaveState { idle, saved, unsaved, saving, error }

class PageSaveStateNotifier extends Notifier<PageSaveState> {
  @override
  PageSaveState build() => PageSaveState.idle;

  void set(PageSaveState value) => state = value;
}

final pageSaveStateProvider =
    NotifierProvider<PageSaveStateNotifier, PageSaveState>(
  PageSaveStateNotifier.new,
);
