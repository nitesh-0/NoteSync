import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../pairing/widgets/pairing_settings_modal.dart';
import '../../screenshots/widgets/temp_screenshots_drawer.dart';
import '../theme/notion_theme.dart';
import '../vault_providers.dart';

/// Ultra-minimal Notion-style sidebar: navigation happens directly from Home
/// through nested pages and top breadcrumbs.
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
    final homePageId = ref.watch(homePageIdProvider).value;
    final selectedItemId = ref.watch(selectedItemIdProvider);
    final selectedFolderId = ref.watch(selectedFolderIdProvider);
    final themeMode = ref.watch(themeModeProvider);
    final isDark = themeMode == ThemeMode.dark;

    final isHomeSelected =
        (selectedItemId == null && selectedFolderId == null) ||
            (homePageId != null && selectedItemId == homePageId);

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
                  MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: Tooltip(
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
                  ),
              ],
            ),
          ),

          // Primary navigation (Home is the single top-level root!)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Column(
              children: [
                _SidebarActionRow(
                  key: const Key('nav_home_btn'),
                  icon: Icons.home_outlined,
                  label: 'Home',
                  isSelected: isHomeSelected,
                  onTap: () async {
                    await onBeforeSelectItem?.call();
                    ref.read(selectedFolderIdProvider.notifier).select(null);
                    ref
                        .read(selectedItemIdProvider.notifier)
                        .select(homePageId);
                    onItemActivated?.call();
                  },
                ),
                _SidebarActionRow(
                  key: const Key('new_root_note_btn'),
                  icon: Icons.edit_note_rounded,
                  label: 'New page',
                  onTap: () async {
                    await onBeforeSelectItem?.call();
                    final String homeId =
                        homePageId ?? await ref.read(homePageIdProvider.future);
                    if (!context.mounted) return;
                    await _instantCreatePage(context, ref, homeId);
                    onItemActivated?.call();
                  },
                ),
                if (Platform.isLinux)
                  _SidebarActionRow(
                    key: const Key('temp_screenshots_btn'),
                    icon: Icons.photo_library_outlined,
                    label: 'Temp screenshots',
                    onTap: () => showTempScreenshotsDrawer(context),
                  ),
              ],
            ),
          ),

          const Spacer(),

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
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Tooltip(
                    message: 'Import file',
                    child: InkWell(
                      key: const Key('import_root_file_btn'),
                      borderRadius: BorderRadius.circular(6),
                      hoverColor: colors.surfaceHover,
                      onTap: () async {
                        final String homeId = homePageId ??
                            await ref.read(homePageIdProvider.future);
                        if (!context.mounted) return;
                        await _handleImportFile(
                          context,
                          ref,
                          homeId,
                          onItemActivated: onItemActivated,
                        );
                      },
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
                ),
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Tooltip(
                    message:
                        isDark ? 'Switch to light mode' : 'Switch to dark mode',
                    child: InkWell(
                      key: const Key('theme_toggle_btn'),
                      borderRadius: BorderRadius.circular(6),
                      hoverColor: colors.surfaceHover,
                      onTap: () =>
                          ref.read(themeModeProvider.notifier).toggle(),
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
      cursor: SystemMouseCursors.click,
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

Future<void> _instantCreatePage(
  BuildContext context,
  WidgetRef ref,
  String parentId,
) async {
  try {
    final page = await ref
        .read(vaultServiceProvider)
        .createUntitledPage(parentId: parentId);
    ref.read(autoFocusTitleItemIdProvider.notifier).request(page.id);
    ref.read(selectedFolderIdProvider.notifier).select(null);
    ref.read(selectedItemIdProvider.notifier).select(page.id);
  } catch (e) {
    if (context.mounted) _showError(context, e);
  }
}

Future<void> _handleImportFile(
  BuildContext context,
  WidgetRef ref,
  String parentId, {
  VoidCallback? onItemActivated,
}) async {
  try {
    final imported = await ref
        .read(fileImportServiceProvider)
        .pickAndImportFile(parentId: parentId);
    if (imported == null) return;
    ref.read(selectedFolderIdProvider.notifier).select(null);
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
