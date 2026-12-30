import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../core/storage/app_database.dart';
import 'theme/notion_theme.dart';
import 'vault_providers.dart';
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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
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
            VaultItem? selectedItem;
            if (selectedItemId != null) {
              for (final item in allItems) {
                if (item.id == selectedItemId) {
                  selectedItem = item;
                  break;
                }
              }
            }

            if (selectedItem != null) {
              if (selectedItem.type == ItemType.note) {
                return NoteEditorPane(
                  key: _editorKey,
                  item: selectedItem,
                );
              }
              if (selectedItem.type == ItemType.file) {
                return FileViewerPane(item: selectedItem);
              }
            }

            VaultItem? selectedFolder;
            if (selectedFolderId != null) {
              for (final item in allItems) {
                if (item.id == selectedFolderId &&
                    item.type == ItemType.folder) {
                  selectedFolder = item;
                  break;
                }
              }
            }

            return NotionDirectoryPage(
              allItems: allItems,
              folder: selectedFolder,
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
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Pending Sync Queue Inspector will be added in Phase 3.',
                ),
              ),
            );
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
