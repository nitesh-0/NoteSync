import 'package:material_ui/material_ui.dart';

import '../../../core/constants.dart';
import '../../../core/storage/app_database.dart';
import '../../../core/utils/file_utils.dart';
import '../../vault/theme/notion_theme.dart';
import '../delete_flow_service.dart';

/// Notion-styled 3-Way Delete confirmation dialog implementing the exact
/// asymmetric delete semantics from Section 2 (Phase 3).
Future<DeleteMode?> showThreeWayDeleteDialog(
  BuildContext context, {
  required VaultItem item,
  required String currentDeviceRole,
  int descendantCount = 0,
}) {
  return showDialog<DeleteMode>(
    context: context,
    builder: (context) => _ThreeWayDeleteDialog(
      item: item,
      currentDeviceRole: currentDeviceRole,
      descendantCount: descendantCount,
    ),
  );
}

class _ThreeWayDeleteDialog extends StatelessWidget {
  final VaultItem item;
  final String currentDeviceRole;
  final int descendantCount;

  const _ThreeWayDeleteDialog({
    required this.item,
    required this.currentDeviceRole,
    required this.descendantCount,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    final thisLabel =
        currentDeviceRole == DeviceRole.laptop ? 'Laptop' : 'Phone';
    final otherLabel =
        currentDeviceRole == DeviceRole.laptop ? 'Phone' : 'Laptop';
    final displayTitle =
        displayPageTitle(item.name, isNote: item.type == ItemType.note);
    final isFolder = item.type == ItemType.folder;

    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: colors.danger.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      Icons.delete_outline_rounded,
                      size: 19,
                      color: colors.danger,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Delete "$displayTitle"',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: NotionTheme.inter(
                            size: 17,
                            weight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                        Text(
                          isFolder && descendantCount > 0
                              ? 'Applies to this folder and $descendantCount nested item${descendantCount == 1 ? '' : 's'}.'
                              : 'Choose how to handle this ${item.type} across your devices.',
                          style: NotionTheme.inter(
                            size: 12.5,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _DeleteOptionCard(
                key: const Key('delete_here_only_option'),
                icon: Icons.phonelink_erase_outlined,
                title: 'Delete Here Only',
                subtitle:
                    'Remove from $thisLabel. Keep on $otherLabel as local-only.',
                accentColor: colors.textPrimary,
                onTap: () => Navigator.of(context).pop(DeleteMode.deleteHereOnly),
              ),
              const SizedBox(height: 8),
              _DeleteOptionCard(
                key: const Key('delete_other_only_option'),
                icon: Icons.laptop_chromebook_outlined,
                title: 'Delete from $otherLabel, Keep on $thisLabel',
                subtitle:
                    'Keep this copy locally ($thisLabel-only) and queue deletion on $otherLabel.',
                accentColor: colors.accent,
                onTap: () =>
                    Navigator.of(context).pop(DeleteMode.deleteOnOtherOnly),
              ),
              const SizedBox(height: 8),
              _DeleteOptionCard(
                key: const Key('delete_both_option'),
                icon: Icons.delete_forever_outlined,
                title: 'Delete on Both Devices',
                subtitle:
                    'Remove from $thisLabel now and delete from $otherLabel on next sync.',
                accentColor: colors.danger,
                destructive: true,
                onTap: () => Navigator.of(context).pop(DeleteMode.deleteOnBoth),
              ),
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(
                    'Cancel',
                    style: NotionTheme.inter(
                      size: 13.5,
                      weight: FontWeight.w500,
                      color: colors.textSecondary,
                    ),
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

class _DeleteOptionCard extends StatefulWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color accentColor;
  final bool destructive;
  final VoidCallback onTap;

  const _DeleteOptionCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accentColor,
    this.destructive = false,
    required this.onTap,
  });

  @override
  State<_DeleteOptionCard> createState() => _DeleteOptionCardState();
}

class _DeleteOptionCardState extends State<_DeleteOptionCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    final bg = _hover
        ? (widget.destructive
            ? colors.danger.withValues(alpha: 0.08)
            : colors.surfaceHover)
        : colors.calloutBg;
    final border = _hover
        ? (widget.destructive
            ? colors.danger.withValues(alpha: 0.4)
            : colors.borderStrong)
        : colors.border;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(9),
            border: Border.all(color: border),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(widget.icon, size: 18, color: widget.accentColor),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      style: NotionTheme.inter(
                        size: 14,
                        weight: FontWeight.w600,
                        color: widget.destructive
                            ? colors.danger
                            : colors.textPrimary,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.subtitle,
                      style: NotionTheme.inter(
                        size: 12.5,
                        color: colors.textSecondary,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
