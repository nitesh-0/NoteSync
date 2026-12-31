import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../core/storage/app_database.dart';
import '../delete_flow/widgets/sync_queue_inspector_modal.dart';
import '../pairing/pairing_providers.dart';
import '../sync/laptop_server.dart';
import '../sync/sync_providers.dart';
import 'theme/notion_theme.dart';
import 'vault_providers.dart';
import 'vault_service.dart';
import 'widgets/file_viewer_pane.dart';
import 'widgets/folder_tree_sidebar.dart';
import 'widgets/note_editor_pane.dart';
import 'widgets/notion_directory_page.dart';
import 'widgets/sync_status_bar.dart';

/// Responsive Notion-inspired shell for LocalVault:
/// - Wide / Linux desktop: calm warm sidebar + pure paper canvas with slim 44px
///   top breadcrumb bar.
/// - Narrow / Android: slide-out navigation drawer + full-screen paper canvas.
class VaultShell extends ConsumerStatefulWidget {
  const VaultShell({super.key});

  @override
  ConsumerState<VaultShell> createState() => _VaultShellState();
}

class _VaultShellState extends ConsumerState<VaultShell>
    with WidgetsBindingObserver {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final GlobalKey<NoteEditorPaneState> _editorKey =
      GlobalKey<NoteEditorPaneState>();
  LaptopServer? _observedServer;
  late final SyncScheduler _syncScheduler;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _syncScheduler = ref.read(syncSchedulerProvider);
    _observedServer = ref.read(laptopServerProvider);
    _observedServer?.lastSyncAt.addListener(_onLaptopServerSynced);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (Platform.isAndroid) {
        unawaited(_syncScheduler.runSyncNow());
        _syncScheduler.startForegroundPolling();
      } else if (_observedServer?.lastSyncAt.value != null) {
        ref.read(syncBadgeStateProvider.notifier).set(SyncBadgeState.synced);
      }
    });
  }

  void _onLaptopServerSynced() {
    if (!mounted) return;
    if (_observedServer?.lastSyncAt.value != null) {
      ref.read(syncBadgeStateProvider.notifier).set(SyncBadgeState.synced);
    }
  }

  @override
  void dispose() {
    _observedServer?.lastSyncAt.removeListener(_onLaptopServerSynced);
    if (Platform.isAndroid) {
      _syncScheduler.stopForegroundPolling();
    }
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (Platform.isAndroid) {
        unawaited(_syncScheduler.runSyncNow(silent: true));
        _syncScheduler.startForegroundPolling();
      }
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      if (Platform.isAndroid) {
        _syncScheduler.stopForegroundPolling();
      }
      unawaited(_flushEditorIfActive());
    }
  }

  Future<void> _flushEditorIfActive() async {
    await _editorKey.currentState?.flushPendingSave();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    final sidebarVisible = ref.watch(sidebarVisibleProvider);
    final itemsAsync = ref.watch(allItemsProvider);
    final homePageIdAsync = ref.watch(homePageIdProvider);
    final selectedItemId = ref.watch(selectedItemIdProvider);
    final selectedFolderId = ref.watch(selectedFolderIdProvider);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 760;

        final workspace = itemsAsync.when(
          loading: () => ColoredBox(
            color: colors.canvas,
            child: const Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          ),
          error: (err, _) => ColoredBox(
            color: colors.canvas,
            child: Center(
              child: Text(
                'Database error: $err',
                style: NotionTheme.inter(size: 14, color: colors.danger),
              ),
            ),
          ),
          data: (allItems) {
            VaultItem? findById(String? id) {
              if (id == null) return null;
              for (final item in allItems) {
                if (item.id == id) return item;
              }
              return null;
            }

            final preferredHome = pickPreferredHome(allItems);
            final selectedItem = findById(selectedItemId);
            if (selectedItem != null) {
              // If two legacy devices created separate root Home UUIDs,
              // transparently show the winning root Home with synced content.
              final effectiveItem = (preferredHome != null &&
                      selectedItem.parentId == null &&
                      selectedItem.type == ItemType.note &&
                      selectedItem.name == 'Home' &&
                      selectedItem.id != preferredHome.id)
                  ? preferredHome
                  : selectedItem;
              if (effectiveItem.type == ItemType.note) {
                return NoteEditorPane(
                  key: _editorKey,
                  item: effectiveItem,
                );
              }
              if (effectiveItem.type == ItemType.file) {
                return FileViewerPane(item: effectiveItem);
              }
            }

            final selectedFolder = findById(selectedFolderId);
            if (selectedFolder != null &&
                selectedFolder.type == ItemType.folder) {
              return NotionDirectoryPage(
                allItems: allItems,
                folder: selectedFolder,
              );
            }

            // Default Home view: open the real editable Home page using the
            // exact same NoteEditorPane as every other page!
            final homeItem = preferredHome ?? findById(homePageIdAsync.value);
            if (homeItem != null) {
              return NoteEditorPane(
                key: _editorKey,
                item: homeItem,
              );
            }

            if (homePageIdAsync.hasError) {
              return ColoredBox(
                color: colors.canvas,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Could not open Home page: ${homePageIdAsync.error}',
                          textAlign: TextAlign.center,
                          style: NotionTheme.inter(
                            size: 13.5,
                            color: colors.danger,
                          ),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton(
                          onPressed: () => ref.invalidate(homePageIdProvider),
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            if (homePageIdAsync.hasValue) {
              // Home ID resolved but not yet visible in the items stream;
              // refresh cleanly rather than spinning forever.
              return ColoredBox(
                color: colors.canvas,
                child: Center(
                  child: TextButton(
                    onPressed: () => ref.invalidate(homePageIdProvider),
                    child: const Text('Open Home'),
                  ),
                ),
              );
            }

            return ColoredBox(
              color: colors.canvas,
              child: const SizedBox.shrink(),
            );
          },
        );

        final topBar = VaultTopAppBar(
          isWideLayout: isWide,
          onOpenDrawer: () => _scaffoldKey.currentState?.openDrawer(),
          onToggleSidebar: () =>
              ref.read(sidebarVisibleProvider.notifier).toggle(),
          onBeforeSync: _flushEditorIfActive,
          onStatusPillTap: () {
            showSyncQueueInspectorModal(context);
          },
        );

        return Scaffold(
          key: _scaffoldKey,
          backgroundColor: colors.canvas,
          drawer: isWide
              ? null
              : Drawer(
                  width: 280,
                  backgroundColor: colors.sidebar,
                  surfaceTintColor: Colors.transparent,
                  child: SafeArea(
                    child: FolderTreeSidebar(
                      onBeforeSelectItem: _flushEditorIfActive,
                      onItemActivated: () {
                        if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
                          Navigator.of(context).pop();
                        }
                      },
                    ),
                  ),
                ),
          body: isWide
              ? Row(
                  children: [
                    if (sidebarVisible) ...[
                      SizedBox(
                        width: 248,
                        child: FolderTreeSidebar(
                          onBeforeSelectItem: _flushEditorIfActive,
                          onCollapseSidebar: () => ref
                              .read(sidebarVisibleProvider.notifier)
                              .setVisible(false),
                        ),
                      ),
                      Container(width: 1, color: colors.border),
                    ],
                    Expanded(
                      child: Column(
                        children: [
                          topBar,
                          Expanded(child: workspace),
                        ],
                      ),
                    ),
                  ],
                )
              : SafeArea(
                  child: Column(
                    children: [
                      topBar,
                      Expanded(child: workspace),
                    ],
                  ),
                ),
        );
      },
    );
  }
}
