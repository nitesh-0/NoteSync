import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants.dart';
import '../../../core/storage/app_database.dart';
import '../../../core/utils/file_utils.dart';
import '../../delete_flow/delete_flow_providers.dart';
import '../../sync/sync_providers.dart';
import '../theme/notion_theme.dart';
import '../vault_providers.dart';

/// Builds the ordered ancestor chain from root down to [targetId].
List<VaultItem> buildBreadcrumbPath(
  List<VaultItem> allItems,
  String? targetId,
) {
  if (targetId == null) return const [];
  final byId = {for (final item in allItems) item.id: item};
  final path = <VaultItem>[];
  final visited = <String>{};
  String? currentId = targetId;

  while (currentId != null && visited.add(currentId)) {
    final item = byId[currentId];
    if (item == null) break;
    path.add(item);
    currentId = item.parentId;
  }
  return path.reversed.toList();
}

/// Slim 44px Notion-style top breadcrumb bar with quiet sync controls.
class VaultTopAppBar extends ConsumerWidget implements PreferredSizeWidget {
  final bool isWideLayout;
  final VoidCallback? onOpenDrawer;
  final VoidCallback? onToggleSidebar;
  final Future<void> Function()? onBeforeSync;
  final VoidCallback? onStatusPillTap;

  const VaultTopAppBar({
    super.key,
    required this.isWideLayout,
    this.onOpenDrawer,
    this.onToggleSidebar,
    this.onBeforeSync,
    this.onStatusPillTap,
  });

  @override
  Size get preferredSize => const Size.fromHeight(44);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.notion;
    final syncEnabled = ref.watch(syncEnabledProvider).value ?? true;
    final items = ref.watch(allItemsProvider).value ?? const <VaultItem>[];
    final selectedItemId = ref.watch(selectedItemIdProvider);
    final selectedFolderId = ref.watch(selectedFolderIdProvider);
    final sidebarVisible = ref.watch(sidebarVisibleProvider);
    final saveState = ref.watch(pageSaveStateProvider);
    final pendingCount = ref.watch(pendingCommandCountProvider);
    final badgeState = ref.watch(syncBadgeStateProvider);
    final homePageId = ref.watch(homePageIdProvider).value;

    final rawTarget = selectedItemId ?? selectedFolderId;
    final fullCrumbs = (rawTarget != null && rawTarget == homePageId)
        ? const <VaultItem>[]
        : buildBreadcrumbPath(items, rawTarget);
    // Avoid duplicating "LocalVault / Home / ..." when nested under Home.
    final crumbs = (fullCrumbs.isNotEmpty &&
            homePageId != null &&
            fullCrumbs.first.id == homePageId)
        ? fullCrumbs.sublist(1)
        : fullCrumbs;

    Future<void> goBackOneLevel() async {
      await onBeforeSync?.call();
      if (crumbs.length >= 2) {
        final parent = crumbs[crumbs.length - 2];
        if (parent.type == ItemType.folder) {
          ref.read(selectedFolderIdProvider.notifier).select(parent.id);
          ref.read(selectedItemIdProvider.notifier).select(null);
          ref.read(expandedFoldersProvider.notifier).expand(parent.id);
        } else {
          ref.read(selectedFolderIdProvider.notifier).select(null);
          ref.read(selectedItemIdProvider.notifier).select(parent.id);
        }
      } else {
        ref.read(selectedFolderIdProvider.notifier).select(null);
        ref.read(selectedItemIdProvider.notifier).select(homePageId);
      }
    }

    final baseStatusLabel = !syncEnabled
        ? 'Sync Paused'
        : switch (badgeState) {
            SyncBadgeState.syncing => 'Syncing…',
            SyncBadgeState.synced => 'Synced',
            SyncBadgeState.error => 'Sync Error',
            SyncBadgeState.paused => 'Sync Paused',
            SyncBadgeState.offline => 'Offline',
          };
    final statusLabel = pendingCount > 0
        ? '$baseStatusLabel • $pendingCount queued'
        : baseStatusLabel;
    final statusDotColor = !syncEnabled
        ? colors.danger
        : switch (badgeState) {
            SyncBadgeState.synced => colors.success,
            SyncBadgeState.syncing => colors.accent,
            SyncBadgeState.error || SyncBadgeState.paused => colors.danger,
            SyncBadgeState.offline =>
              pendingCount > 0 ? colors.accent : colors.iconMuted,
          };

    return Container(
      height: 44,
      decoration: BoxDecoration(
        color: colors.canvas,
        border: Border(bottom: BorderSide(color: colors.border, width: 1)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        children: [
          if (!isWideLayout || !sidebarVisible)
            _GhostIconButton(
              tooltip: isWideLayout ? 'Open sidebar' : 'Open menu',
              icon: isWideLayout
                  ? Icons.keyboard_double_arrow_right_rounded
                  : Icons.menu_rounded,
              onPressed: isWideLayout ? onToggleSidebar : onOpenDrawer,
            ),
          if (!isWideLayout || !sidebarVisible) const SizedBox(width: 4),
          if (crumbs.isNotEmpty) ...[
            _GhostIconButton(
              key: const Key('top_back_btn'),
              tooltip: crumbs.length >= 2
                  ? 'Back to ${displayPageTitle(crumbs[crumbs.length - 2].name, isNote: crumbs[crumbs.length - 2].type == ItemType.note)}'
                  : 'Back to Home',
              icon: Icons.arrow_back_rounded,
              size: 16,
              onPressed: goBackOneLevel,
            ),
            const SizedBox(width: 2),
          ],
          Expanded(
            child: _BreadcrumbStrip(
              crumbs: crumbs,
              onSelectRoot: () async {
                await onBeforeSync?.call();
                ref.read(selectedFolderIdProvider.notifier).select(null);
                ref.read(selectedItemIdProvider.notifier).select(homePageId);
              },
              onSelectCrumb: (item) async {
                await onBeforeSync?.call();
                if (item.type == ItemType.folder) {
                  ref.read(selectedFolderIdProvider.notifier).select(item.id);
                  ref.read(selectedItemIdProvider.notifier).select(null);
                  ref.read(expandedFoldersProvider.notifier).expand(item.id);
                } else {
                  ref.read(selectedFolderIdProvider.notifier).select(null);
                  ref.read(selectedItemIdProvider.notifier).select(item.id);
                }
              },
            ),
          ),
          if (selectedItemId != null && saveState != PageSaveState.idle) ...[
            _TopSaveLabel(state: saveState),
            const SizedBox(width: 12),
          ],
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: InkWell(
              key: const Key('status_pill_button'),
              borderRadius: BorderRadius.circular(6),
              hoverColor: colors.surfaceHover,
              onTap: onStatusPillTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: statusDotColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      statusLabel,
                      style: NotionTheme.inter(
                        size: 12.5,
                        weight: FontWeight.w500,
                        color: colors.textSecondary,
                        height: 1.1,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Tooltip(
              message: syncEnabled
                  ? 'Sync enabled (click to pause)'
                  : 'Sync paused (click to enable)',
              child: SizedBox(
                height: 28,
                child: FittedBox(
                  child: Switch(
                    key: const Key('top_sync_toggle'),
                    value: syncEnabled,
                    activeThumbColor: Colors.white,
                    activeTrackColor: colors.accent,
                    inactiveThumbColor: Colors.white,
                    inactiveTrackColor: colors.borderStrong,
                    trackOutlineColor:
                        WidgetStateProperty.all(Colors.transparent),
                    onChanged: (value) async {
                      await ref.read(vaultDaoProvider).setSyncEnabled(value);
                    },
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 2),
          _GhostIconButton(
            key: const Key('sync_now_button'),
            tooltip: 'Sync now',
            icon: Icons.sync_rounded,
            size: 17,
            onPressed: () async {
              if (onBeforeSync != null) {
                await onBeforeSync!();
              }
              final message = await ref.read(syncCallbackProvider)();
              if (context.mounted) {
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      content: Text(message),
                      duration: const Duration(seconds: 2),
                    ),
                  );
              }
            },
          ),
        ],
      ),
    );
  }
}

class _TopSaveLabel extends StatelessWidget {
  final PageSaveState state;
  const _TopSaveLabel({required this.state});

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    final (label, color) = switch (state) {
      PageSaveState.saved => ('Saved', colors.textTertiary),
      PageSaveState.unsaved => ('Editing…', colors.textTertiary),
      PageSaveState.saving => ('Saving…', colors.textSecondary),
      PageSaveState.error => ('Save failed', colors.danger),
      PageSaveState.idle => ('', colors.textTertiary),
    };
    return Text(
      label,
      style: NotionTheme.inter(
        size: 12.5,
        weight: FontWeight.w400,
        color: color,
        height: 1.1,
      ),
    );
  }
}

class _BreadcrumbStrip extends StatelessWidget {
  final List<VaultItem> crumbs;
  final VoidCallback onSelectRoot;
  final void Function(VaultItem) onSelectCrumb;

  const _BreadcrumbStrip({
    required this.crumbs,
    required this.onSelectRoot,
    required this.onSelectCrumb,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _CrumbChip(
            label: 'LocalVault',
            icon: Icons.home_outlined,
            isActive: crumbs.isEmpty,
            onTap: onSelectRoot,
          ),
          for (var i = 0; i < crumbs.length; i++) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Text(
                '/',
                style: NotionTheme.inter(
                  size: 13,
                  color: colors.textTertiary,
                  height: 1.1,
                ),
              ),
            ),
            _CrumbChip(
              label: displayPageTitle(
                crumbs[i].name,
                isNote: crumbs[i].type == ItemType.note,
              ),
              icon: crumbs[i].type == ItemType.folder
                  ? Icons.folder_outlined
                  : crumbs[i].type == ItemType.note
                      ? Icons.article_outlined
                      : isImageMimeType(crumbs[i].mimeType)
                          ? Icons.image_outlined
                          : Icons.insert_drive_file_outlined,
              isActive: i == crumbs.length - 1,
              onTap: () => onSelectCrumb(crumbs[i]),
            ),
          ],
        ],
      ),
    );
  }
}

class _CrumbChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool isActive;
  final VoidCallback onTap;

  const _CrumbChip({
    required this.label,
    required this.icon,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: InkWell(
        borderRadius: BorderRadius.circular(5),
        hoverColor: colors.surfaceHover,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 14,
                color: isActive ? colors.textPrimary : colors.textSecondary,
              ),
              const SizedBox(width: 5),
              Text(
                label,
                style: NotionTheme.inter(
                  size: 13.5,
                  weight: isActive ? FontWeight.w500 : FontWeight.w400,
                  color: isActive ? colors.textPrimary : colors.textSecondary,
                  height: 1.15,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GhostIconButton extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  final double size;
  final VoidCallback? onPressed;

  const _GhostIconButton({
    super.key,
    required this.tooltip,
    required this.icon,
    this.size = 18,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          borderRadius: BorderRadius.circular(5),
          hoverColor: colors.surfaceHover,
          onTap: onPressed,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Icon(icon, size: size, color: colors.textSecondary),
          ),
        ),
      ),
    );
  }
}
