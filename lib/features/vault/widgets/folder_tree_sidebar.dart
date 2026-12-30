import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants.dart';
import '../../../core/storage/app_database.dart';
import '../../../core/utils/file_utils.dart';
import '../../delete_flow/delete_flow_ui.dart';
import '../../pairing/widgets/pairing_settings_modal.dart';
import '../theme/notion_theme.dart';
import '../vault_providers.dart';
import 'vault_dialogs.dart';

enum _TreeMenuAction {
  newSubfolder,
  newPage,
  importFile,
  rename,
  move,
  reEnableSync,
  delete,
}

/// Notion-style calm left sidebar with instant inline page/folder creation,
/// hover-revealed `+` and `⋯` actions, and zero visual clutter.
class FolderTreeSidebar extends ConsumerWidget {
  final VoidCallback? onItemActivated;
  final Future<void> Function()? onBeforeSelectItem;
  final VoidCallback? onCollapseSidebar;

  const FolderTreeSidebar({
    super.key,
    this.onItemActivated,
    this.onBeforeSelectItem,
    this.onCollapseSidebar,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.notion;
    final itemsAsync = ref.watch(allItemsProvider);
    final selectedFolderId = ref.watch(selectedFolderIdProvider);
    final selectedItemId = ref.watch(selectedItemIdProvider);
    final themeMode = ref.watch(themeModeProvider);
    final isDark = themeMode == ThemeMode.dark;

    return ColoredBox(
      color: colors.sidebar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Workspace header
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
            child: Row(
              children: [
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: colors.textPrimary,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    'L',
                    style: NotionTheme.inter(
                      size: 13,
                      weight: FontWeight.w700,
                      color: colors.canvas,
                      height: 1.0,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'LocalVault',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NotionTheme.inter(
                      size: 14,
                      weight: FontWeight.w600,
                      color: colors.textPrimary,
                      height: 1.2,
                    ),
                  ),
                ),
                if (onCollapseSidebar != null)
                  Tooltip(
                    message: 'Close sidebar',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(5),
                      hoverColor: colors.surfaceHover,
                      onTap: onCollapseSidebar,
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          Icons.keyboard_double_arrow_left_rounded,
                          size: 17,
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),

          // Primary Notion quick navigation rows
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            child: Column(
              children: [
                _SidebarActionRow(
                  icon: Icons.home_outlined,
                  label: 'Home',
                  isSelected:
                      selectedFolderId == null && selectedItemId == null,
                  onTap: () async {
                    await onBeforeSelectItem?.call();
                    ref.read(selectedFolderIdProvider.notifier).select(null);
                    ref.read(selectedItemIdProvider.notifier).select(null);
                    onItemActivated?.call();
                  },
                ),
                _SidebarActionRow(
                  key: const Key('new_root_note_btn'),
                  icon: Icons.edit_note_rounded,
                  label: 'New page',
                  onTap: () async {
                    await onBeforeSelectItem?.call();
                    if (!context.mounted) return;
                    await _instantCreatePage(context, ref, selectedFolderId);
                    onItemActivated?.call();
                  },
                ),
                _SidebarActionRow(
                  key: const Key('new_root_folder_btn'),
                  icon: Icons.create_new_folder_outlined,
                  label: 'New folder',
                  onTap: () async {
                    await onBeforeSelectItem?.call();
                    if (!context.mounted) return;
                    await _instantCreateFolder(context, ref, selectedFolderId);
                    onItemActivated?.call();
                  },
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 10, 4),
            child: Text(
              'PAGES',
              style: NotionTheme.inter(
                size: 11,
                weight: FontWeight.w600,
                letterSpacing: 0.5,
                color: colors.textTertiary,
                height: 1.2,
              ),
            ),
          ),

          Expanded(
            child: itemsAsync.when(
              loading: () => const Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
              error: (err, _) => Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                  'Failed to load: $err',
                  style: NotionTheme.inter(size: 13, color: colors.danger),
                ),
              ),
              data: (allItems) {
                if (allItems.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                    child: Text(
                      'No pages yet',
                      style: NotionTheme.inter(
                        size: 13,
                        color: colors.textTertiary,
                      ),
                    ),
                  );
                }

                final byParent = <String?, List<VaultItem>>{};
                for (final item in allItems) {
                  byParent.putIfAbsent(item.parentId, () => []).add(item);
                }
                final rootChildren = byParent[null] ?? const <VaultItem>[];

                return ListView(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  children: [
                    for (final item in rootChildren)
                      _NotionTreeRow(
                        item: item,
                        depth: 0,
                        byParent: byParent,
                        allItems: allItems,
                        onBeforeSelectItem: onBeforeSelectItem,
                        onItemActivated: onItemActivated,
                      ),
                  ],
                );
              },
            ),
          ),

          // Quiet bottom utility bar
          Container(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: colors.border, width: 1)),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: _SidebarActionRow(
                    key: const Key('open_settings_btn'),
                    icon: Icons.settings_outlined,
                    label: 'Settings',
                    compact: true,
                    onTap: () => showSettingsPairingModal(context),
                  ),
                ),
                Tooltip(
                  message: 'Import file',
                  child: InkWell(
                    key: const Key('import_root_file_btn'),
                    borderRadius: BorderRadius.circular(6),
                    hoverColor: colors.surfaceHover,
                    onTap: () => _handleImportFile(
                      context,
                      ref,
                      selectedFolderId,
                      onItemActivated: onItemActivated,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Icon(
                        Icons.upload_file_outlined,
                        size: 16,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                ),
                Tooltip(
                  message: isDark ? 'Switch to light mode' : 'Switch to dark mode',
                  child: InkWell(
                    key: const Key('theme_toggle_btn'),
                    borderRadius: BorderRadius.circular(6),
                    hoverColor: colors.surfaceHover,
                    onTap: () => ref.read(themeModeProvider.notifier).toggle(),
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Icon(
                        isDark
                            ? Icons.light_mode_outlined
                            : Icons.dark_mode_outlined,
                        size: 16,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SidebarActionRow extends StatefulWidget {
  final IconData icon;
  final String label;
  final bool isSelected;
  final bool compact;
  final VoidCallback onTap;

  const _SidebarActionRow({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.isSelected = false,
    this.compact = false,
  });

  @override
  State<_SidebarActionRow> createState() => _SidebarActionRowState();
}

class _SidebarActionRowState extends State<_SidebarActionRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    final bg = widget.isSelected
        ? colors.surfaceSelected
        : _hover
            ? colors.surfaceHover
            : Colors.transparent;

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          height: widget.compact ? 29 : 31,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            children: [
              Icon(
                widget.icon,
                size: 16.5,
                color: widget.isSelected
                    ? colors.textPrimary
                    : colors.textSecondary,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NotionTheme.inter(
                    size: 13.5,
                    weight:
                        widget.isSelected ? FontWeight.w600 : FontWeight.w500,
                    color: widget.isSelected
                        ? colors.textPrimary
                        : colors.textSecondary,
                    height: 1.2,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NotionTreeRow extends ConsumerStatefulWidget {
  final VaultItem item;
  final int depth;
  final Map<String?, List<VaultItem>> byParent;
  final List<VaultItem> allItems;
  final Future<void> Function()? onBeforeSelectItem;
  final VoidCallback? onItemActivated;

  const _NotionTreeRow({
    required this.item,
    required this.depth,
    required this.byParent,
    required this.allItems,
    required this.onBeforeSelectItem,
    required this.onItemActivated,
  });

  @override
  ConsumerState<_NotionTreeRow> createState() => _NotionTreeRowState();
}

class _NotionTreeRowState extends ConsumerState<_NotionTreeRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    final item = widget.item;
    final expanded = ref.watch(expandedFoldersProvider).contains(item.id);
    final selectedItemId = ref.watch(selectedItemIdProvider);
    final selectedFolderId = ref.watch(selectedFolderIdProvider);

    final isFolder = item.type == ItemType.folder;
    final isNote = item.type == ItemType.note;
    final isSelected = isFolder
        ? selectedItemId == null && selectedFolderId == item.id
        : selectedItemId == item.id;
    final isLocalOnly = item.syncScope != SyncScope.both;
    final children =
        isFolder ? (widget.byParent[item.id] ?? const <VaultItem>[]) : const <VaultItem>[];

    final bg = isSelected
        ? colors.surfaceSelected
        : _hover
            ? colors.surfaceHover
            : Colors.transparent;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MouseRegion(
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: Container(
            height: 30,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(6),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(6),
              onTap: () async {
                await widget.onBeforeSelectItem?.call();
                if (isFolder) {
                  ref.read(selectedFolderIdProvider.notifier).select(item.id);
                  ref.read(selectedItemIdProvider.notifier).select(null);
                  ref.read(expandedFoldersProvider.notifier).expand(item.id);
                } else {
                  ref
                      .read(selectedFolderIdProvider.notifier)
                      .select(item.parentId);
                  ref.read(selectedItemIdProvider.notifier).select(item.id);
                  widget.onItemActivated?.call();
                }
              },
              child: Padding(
                padding: EdgeInsets.only(
                  left: 4.0 + widget.depth * 14.0,
                  right: 2,
                ),
                child: Row(
                  children: [
                    if (isFolder)
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => ref
                            .read(expandedFoldersProvider.notifier)
                            .toggle(item.id),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 2,
                            vertical: 4,
                          ),
                          child: Icon(
                            expanded
                                ? Icons.keyboard_arrow_down_rounded
                                : Icons.keyboard_arrow_right_rounded,
                            size: 16,
                            color: colors.iconMuted,
                          ),
                        ),
                      )
                    else
                      const SizedBox(width: 20),
                    Icon(
                      _iconForItem(item, expanded: expanded),
                      size: 16,
                      color: isSelected ? colors.textPrimary : colors.iconMuted,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        displayPageTitle(item.name, isNote: isNote),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NotionTheme.inter(
                          size: 13.5,
                          weight:
                              isSelected ? FontWeight.w500 : FontWeight.w400,
                          color: isSelected
                              ? colors.textPrimary
                              : colors.textSecondary,
                          height: 1.2,
                        ),
                      ),
                    ),
                    if (isLocalOnly && !_hover)
                      Tooltip(
                        message: 'Local only',
                        child: Container(
                          width: 6,
                          height: 6,
                          margin: const EdgeInsets.only(right: 8),
                          decoration: BoxDecoration(
                            color: colors.textTertiary,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    if (_hover || isSelected) ...[
                      if (isFolder)
                        Tooltip(
                          message: 'Add page inside',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(4),
                            hoverColor: colors.borderStrong,
                            onTap: () async {
                              await widget.onBeforeSelectItem?.call();
                              if (!context.mounted) return;
                              await _instantCreatePage(context, ref, item.id);
                              widget.onItemActivated?.call();
                            },
                            child: Padding(
                              padding: const EdgeInsets.all(3),
                              child: Icon(
                                Icons.add_rounded,
                                size: 15,
                                color: colors.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      PopupMenuButton<_TreeMenuAction>(
                        tooltip: 'More options',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 180),
                        child: Padding(
                          padding: const EdgeInsets.all(3),
                          child: Icon(
                            Icons.more_horiz_rounded,
                            size: 15,
                            color: colors.textSecondary,
                          ),
                        ),
                        onSelected: (action) => _onMenuAction(
                          context,
                          ref,
                          action,
                          item,
                          widget.allItems,
                          onItemActivated: widget.onItemActivated,
                        ),
                        itemBuilder: (context) => [
                          if (isFolder) ...[
                            const PopupMenuItem(
                              value: _TreeMenuAction.newPage,
                              child: _MenuRow(
                                icon: Icons.article_outlined,
                                label: 'New page inside',
                              ),
                            ),
                            const PopupMenuItem(
                              value: _TreeMenuAction.newSubfolder,
                              child: _MenuRow(
                                icon: Icons.create_new_folder_outlined,
                                label: 'New folder inside',
                              ),
                            ),
                            const PopupMenuItem(
                              value: _TreeMenuAction.importFile,
                              child: _MenuRow(
                                icon: Icons.upload_file_outlined,
                                label: 'Import file here',
                              ),
                            ),
                            const PopupMenuDivider(),
                          ],
                          const PopupMenuItem(
                            value: _TreeMenuAction.rename,
                            child: _MenuRow(
                              icon: Icons.drive_file_rename_outline,
                              label: 'Rename',
                            ),
                          ),
                          const PopupMenuItem(
                            value: _TreeMenuAction.move,
                            child: _MenuRow(
                              icon: Icons.drive_file_move_outlined,
                              label: 'Move to…',
                            ),
                          ),
                          if (isLocalOnly)
                            const PopupMenuItem(
                              value: _TreeMenuAction.reEnableSync,
                              child: _MenuRow(
                                icon: Icons.sync_rounded,
                                label: 'Re-enable sync',
                              ),
                            ),
                          const PopupMenuDivider(),
                          PopupMenuItem(
                            value: _TreeMenuAction.delete,
                            child: _MenuRow(
                              icon: Icons.delete_outline_rounded,
                              label: 'Delete…',
                              color: colors.danger,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
        if (isFolder && expanded)
          for (final child in children)
            _NotionTreeRow(
              item: child,
              depth: widget.depth + 1,
              byParent: widget.byParent,
              allItems: widget.allItems,
              onBeforeSelectItem: widget.onBeforeSelectItem,
              onItemActivated: widget.onItemActivated,
            ),
      ],
    );
  }

  IconData _iconForItem(VaultItem item, {required bool expanded}) {
    if (item.type == ItemType.folder) {
      return expanded ? Icons.folder_open_outlined : Icons.folder_outlined;
    }
    if (item.type == ItemType.note) return Icons.article_outlined;
    if (isImageMimeType(item.mimeType)) return Icons.image_outlined;
    if (isPdfMimeType(item.mimeType)) return Icons.picture_as_pdf_outlined;
    return Icons.insert_drive_file_outlined;
  }
}

class _MenuRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color? color;
  const _MenuRow({required this.icon, required this.label, this.color});

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    final fg = color ?? colors.textPrimary;
    return Row(
      children: [
        Icon(icon, size: 16, color: color ?? colors.textSecondary),
        const SizedBox(width: 10),
        Text(
          label,
          style: NotionTheme.inter(size: 13.5, color: fg),
        ),
      ],
    );
  }
}

Future<void> _onMenuAction(
  BuildContext context,
  WidgetRef ref,
  _TreeMenuAction action,
  VaultItem item,
  List<VaultItem> allItems, {
  VoidCallback? onItemActivated,
}) async {
  switch (action) {
    case _TreeMenuAction.newPage:
      await _instantCreatePage(context, ref, item.id);
      onItemActivated?.call();
    case _TreeMenuAction.newSubfolder:
      await _instantCreateFolder(context, ref, item.id);
    case _TreeMenuAction.importFile:
      await _handleImportFile(
        context,
        ref,
        item.id,
        onItemActivated: onItemActivated,
      );
    case _TreeMenuAction.rename:
      final newName = await showNameInputDialog(
        context,
        title: 'Rename',
        label: 'Name',
        initialValue: displayPageTitle(
          item.name,
          isNote: item.type == ItemType.note,
        ),
        confirmLabel: 'Rename',
      );
      if (newName == null || newName == item.name) return;
      try {
        await ref.read(vaultServiceProvider).renameItem(item.id, newName);
      } catch (e) {
        if (context.mounted) _showError(context, e);
      }
    case _TreeMenuAction.move:
      final destination = await showMoveItemDialog(
        context,
        item: item,
        allItems: allItems,
      );
      if (destination == null || destination.folderId == item.parentId) return;
      try {
        await ref
            .read(vaultServiceProvider)
            .moveItem(item.id, destination.folderId);
        if (destination.folderId != null) {
          ref
              .read(expandedFoldersProvider.notifier)
              .expand(destination.folderId!);
        }
      } catch (e) {
        if (context.mounted) _showError(context, e);
      }
    case _TreeMenuAction.reEnableSync:
      await triggerReEnableSync(context, ref, item);
    case _TreeMenuAction.delete:
      await triggerThreeWayDelete(context, ref, item);
  }
}

Future<void> _instantCreatePage(
  BuildContext context,
  WidgetRef ref,
  String? parentId,
) async {
  try {
    final page = await ref
        .read(vaultServiceProvider)
        .createUntitledPage(parentId: parentId);
    if (parentId != null) {
      ref.read(expandedFoldersProvider.notifier).expand(parentId);
    }
    ref.read(autoFocusTitleItemIdProvider.notifier).request(page.id);
    ref.read(selectedFolderIdProvider.notifier).select(parentId);
    ref.read(selectedItemIdProvider.notifier).select(page.id);
  } catch (e) {
    if (context.mounted) _showError(context, e);
  }
}

Future<void> _instantCreateFolder(
  BuildContext context,
  WidgetRef ref,
  String? parentId,
) async {
  try {
    final folder = await ref
        .read(vaultServiceProvider)
        .createUntitledFolder(parentId: parentId);
    if (parentId != null) {
      ref.read(expandedFoldersProvider.notifier).expand(parentId);
    }
    ref.read(autoFocusTitleItemIdProvider.notifier).request(folder.id);
    ref.read(selectedFolderIdProvider.notifier).select(folder.id);
    ref.read(selectedItemIdProvider.notifier).select(null);
  } catch (e) {
    if (context.mounted) _showError(context, e);
  }
}

Future<void> _handleImportFile(
  BuildContext context,
  WidgetRef ref,
  String? parentId, {
  VoidCallback? onItemActivated,
}) async {
  try {
    final imported = await ref
        .read(fileImportServiceProvider)
        .pickAndImportFile(parentId: parentId);
    if (imported == null) return;
    if (parentId != null) {
      ref.read(expandedFoldersProvider.notifier).expand(parentId);
    }
    ref.read(selectedFolderIdProvider.notifier).select(parentId);
    ref.read(selectedItemIdProvider.notifier).select(imported.id);
    onItemActivated?.call();
  } catch (e) {
    if (context.mounted) _showError(context, e);
  }
}

void _showError(BuildContext context, Object error) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text('Error: $error')),
  );
}
