import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants.dart';
import '../../../core/storage/app_database.dart';
import '../../../core/utils/file_utils.dart';
import '../../delete_flow/delete_flow_providers.dart';
import '../../pairing/pairing_providers.dart';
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
  Size get preferredSize => const Size.fromHeight(66);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.notion;
    final syncEnabled = ref.watch(syncEnabledProvider).value ?? true;
    final items = ref.watch(allItemsProvider).value ?? const <VaultItem>[];
    final pairedPeers =
        ref.watch(pairedPeersProvider).value ?? const <PeerRecord>[];
    final selectedItemId = ref.watch(selectedItemIdProvider);
    final selectedFolderId = ref.watch(selectedFolderIdProvider);
    final sidebarVisible = ref.watch(sidebarVisibleProvider);
    final saveState = ref.watch(pageSaveStateProvider);
    final pendingCount = ref.watch(pendingCommandCountProvider);
    final badgeState = ref.watch(syncBadgeStateProvider);
    final homePageId = ref.watch(homePageIdProvider).value;
    final isDark = ref.watch(themeModeProvider) == ThemeMode.dark;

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

    final isOffline = syncEnabled && badgeState == SyncBadgeState.offline;
    final showStatusPill = !isOffline || pendingCount > 0;
    final baseStatusLabel = !syncEnabled
        ? 'Sync Paused'
        : switch (badgeState) {
            SyncBadgeState.syncing => 'Syncing…',
            SyncBadgeState.synced => 'Synced',
            SyncBadgeState.error => 'Sync Error',
            SyncBadgeState.paused => 'Sync Paused',
            SyncBadgeState.offline => '',
          };
    final statusLabel = pendingCount > 0
        ? (baseStatusLabel.isEmpty
            ? '$pendingCount queued'
            : '$baseStatusLabel • $pendingCount queued')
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

    final itemGap = isWideLayout ? 14.0 : 8.0;

    return Container(
      height: 66,
      decoration: BoxDecoration(
        color: colors.canvas,
        border: Border(bottom: BorderSide(color: colors.border, width: 1)),
      ),
      padding: EdgeInsets.symmetric(horizontal: isWideLayout ? 18 : 10),
      child: Row(
        children: [
          if (!isWideLayout || !sidebarVisible)
            _GhostIconButton(
              tooltip: isWideLayout ? 'Open sidebar' : 'Open menu',
              icon: isWideLayout
                  ? Icons.keyboard_double_arrow_right_rounded
                  : Icons.menu_rounded,
              size: 22,
              onPressed: isWideLayout ? onToggleSidebar : onOpenDrawer,
            ),
          if (!isWideLayout || !sidebarVisible) SizedBox(width: isWideLayout ? 8 : 4),
          if (crumbs.isNotEmpty) ...[
            _GhostIconButton(
              key: const Key('top_back_btn'),
              tooltip: crumbs.length >= 2
                  ? 'Back to ${displayPageTitle(crumbs[crumbs.length - 2].name, isNote: crumbs[crumbs.length - 2].type == ItemType.note)}'
                  : 'Back to Home',
              icon: Icons.arrow_back_rounded,
              size: 20,
              onPressed: goBackOneLevel,
            ),
            SizedBox(width: isWideLayout ? 6 : 2),
          ],
          if (isWideLayout)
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
            )
          else
            const Spacer(),
          if (isWideLayout &&
              selectedItemId != null &&
              saveState != PageSaveState.idle) ...[
            _TopSaveLabel(state: saveState),
            SizedBox(width: itemGap),
          ],
          _ConnectedDevicesBadge(
            key: const Key('connected_devices_badge'),
            peers: pairedPeers,
          ),
          if (showStatusPill) ...[
            SizedBox(width: itemGap),
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: InkWell(
                key: const Key('status_pill_button'),
                mouseCursor: SystemMouseCursors.click,
                borderRadius: BorderRadius.circular(7),
                hoverColor: colors.surfaceHover,
                onTap: onStatusPillTap,
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: isWideLayout ? 10 : 6,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: statusDotColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 7),
                      Text(
                        statusLabel,
                        style: NotionTheme.inter(
                          size: isWideLayout ? 14 : 12.5,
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
          ],
          SizedBox(width: itemGap),
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Tooltip(
              message: syncEnabled
                  ? 'Sync enabled (click to pause)'
                  : 'Sync paused (click to enable)',
              child: SizedBox(
                height: 34,
                child: FittedBox(
                  child: Switch(
                    key: const Key('top_sync_toggle'),
                    mouseCursor: SystemMouseCursors.click,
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
          SizedBox(width: itemGap),
          _GhostIconButton(
            key: const Key('sync_now_button'),
            tooltip: 'Sync now',
            icon: Icons.sync_rounded,
            size: 20,
            bordered: true,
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
          SizedBox(width: isWideLayout ? 10 : 6),
          _GhostIconButton(
            key: const Key('theme_toggle_btn'),
            tooltip: isDark ? 'Switch to light mode' : 'Switch to dark mode',
            icon: isDark
                ? Icons.light_mode_outlined
                : Icons.dark_mode_outlined,
            size: 20,
            bordered: true,
            onPressed: () => ref.read(themeModeProvider.notifier).toggle(),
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
        size: 14,
        weight: FontWeight.w400,
        color: color,
        height: 1.1,
      ),
    );
  }
}

/// Shows the paired/connected device count with an in-place hover (or tap)
/// popup listing each device's name.
class _ConnectedDevicesBadge extends StatefulWidget {
  final List<PeerRecord> peers;

  const _ConnectedDevicesBadge({
    super.key,
    required this.peers,
  });

  @override
  State<_ConnectedDevicesBadge> createState() => _ConnectedDevicesBadgeState();
}

class _ConnectedDevicesBadgeState extends State<_ConnectedDevicesBadge> {
  final LayerLink _link = LayerLink();
  OverlayEntry? _popup;

  @override
  void dispose() {
    _hidePopup();
    super.dispose();
  }

  void _showPopup() {
    if (_popup != null || !mounted) return;
    final overlay = Overlay.maybeOf(context);
    if (overlay == null) return;
    _popup = OverlayEntry(
      builder: (overlayContext) {
        final colors = overlayContext.notion;
        final peers = widget.peers;
        return Positioned(
          child: CompositedTransformFollower(
            link: _link,
            showWhenUnlinked: false,
            targetAnchor: Alignment.bottomRight,
            followerAnchor: Alignment.topRight,
            offset: const Offset(0, 8),
            child: Align(
              alignment: Alignment.topRight,
              child: Material(
                type: MaterialType.transparency,
                child: Container(
                  key: const Key('connected_devices_popup'),
                  constraints: const BoxConstraints(minWidth: 180, maxWidth: 260),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colors.canvas,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: colors.borderStrong, width: 1.2),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.16),
                        blurRadius: 14,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Connected devices (${peers.length})',
                        style: NotionTheme.inter(
                          size: 12,
                          weight: FontWeight.w600,
                          color: colors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (peers.isEmpty)
                        Text(
                          'No devices paired yet',
                          style: NotionTheme.inter(
                            size: 13,
                            color: colors.textTertiary,
                          ),
                        )
                      else
                        for (final peer in peers)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.devices_rounded,
                                  size: 15,
                                  color: colors.accent,
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    peer.peerName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: NotionTheme.inter(
                                      size: 13.5,
                                      weight: FontWeight.w500,
                                      color: colors.textPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
    overlay.insert(_popup!);
  }

  void _hidePopup() {
    _popup?.remove();
    _popup = null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    final count = widget.peers.length;
    return CompositedTransformTarget(
      link: _link,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => _showPopup(),
        onExit: (_) => _hidePopup(),
        child: GestureDetector(
          onTap: () => _popup == null ? _showPopup() : _hidePopup(),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              color: colors.calloutBg,
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: colors.border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.devices_rounded,
                  size: 17,
                  color: count > 0 ? colors.textPrimary : colors.textTertiary,
                ),
                const SizedBox(width: 6),
                Text(
                  '$count',
                  style: NotionTheme.inter(
                    size: 13.5,
                    weight: FontWeight.w600,
                    color: count > 0 ? colors.textPrimary : colors.textSecondary,
                    height: 1.1,
                  ),
                ),
              ],
            ),
          ),
        ),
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
            label: 'NoteSync',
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
                  size: 15,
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
        mouseCursor: SystemMouseCursors.click,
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
                size: 17,
                color: isActive ? colors.textPrimary : colors.textSecondary,
              ),
              const SizedBox(width: 7),
              Text(
                label,
                style: NotionTheme.inter(
                  size: 15.5,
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
  final bool bordered;
  final VoidCallback? onPressed;

  const _GhostIconButton({
    super.key,
    required this.tooltip,
    required this.icon,
    this.size = 18,
    this.bordered = false,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    final button = InkWell(
      mouseCursor: SystemMouseCursors.click,
      borderRadius: BorderRadius.circular(bordered ? 8 : 5),
      hoverColor: colors.surfaceHover,
      onTap: onPressed,
      child: Padding(
        padding: EdgeInsets.all(bordered ? 7 : 8),
        child: Icon(
          icon,
          size: size,
          color: bordered ? colors.textPrimary : colors.textSecondary,
        ),
      ),
    );
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: Tooltip(
        message: tooltip,
        child: bordered
            ? DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.calloutBg,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: colors.borderStrong),
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: button,
                ),
              )
            : button,
      ),
    );
  }
}
