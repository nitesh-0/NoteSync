import 'package:material_ui/material_ui.dart';

import '../../../core/constants.dart';
import '../../../core/storage/app_database.dart';
import '../../../core/utils/file_utils.dart';
import '../../vault/theme/notion_theme.dart';
import '../delete_flow_service.dart';

/// Minimal Notion-styled 3-Way Delete confirmation dialog showing only the
/// clear option titles (no extra explanations).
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
    ),
  );
}

class _ThreeWayDeleteDialog extends StatelessWidget {
  final VaultItem item;
  final String currentDeviceRole;

  const _ThreeWayDeleteDialog({
    required this.item,
    required this.currentDeviceRole,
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

    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: colors.danger.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      Icons.delete_outline_rounded,
                      size: 18,
                      color: colors.danger,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Delete "$displayTitle"',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NotionTheme.inter(
                        size: 16.5,
                        weight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 28),
              _DeleteOptionCard(
                key: const Key('delete_here_only_option'),
                icon: Icons.phonelink_erase_outlined,
                title: 'Delete Here Only',
                accentColor: colors.textPrimary,
                onTap: () =>
                    Navigator.of(context).pop(DeleteMode.deleteHereOnly),
              ),
              const SizedBox(height: 16),
              _DeleteOptionCard(
                key: const Key('delete_other_only_option'),
                icon: Icons.laptop_chromebook_outlined,
                title: 'Delete from $otherLabel, Keep on $thisLabel',
                accentColor: colors.accent,
                onTap: () =>
                    Navigator.of(context).pop(DeleteMode.deleteOnOtherOnly),
              ),
              const SizedBox(height: 16),
              _DeleteOptionCard(
                key: const Key('delete_both_option'),
                icon: Icons.delete_forever_outlined,
                title: 'Delete on Both Devices',
                accentColor: colors.danger,
                destructive: true,
                onTap: () => Navigator.of(context).pop(DeleteMode.deleteOnBoth),
              ),
              const SizedBox(height: 22),
              Align(
                alignment: Alignment.centerRight,
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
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
  final Color accentColor;
  final bool destructive;
  final VoidCallback onTap;

  const _DeleteOptionCard({
    super.key,
    required this.icon,
    required this.title,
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
            ? colors.danger.withValues(alpha: 0.7)
            : colors.textSecondary.withValues(alpha: 0.6))
        : (widget.destructive
            ? colors.danger.withValues(alpha: 0.35)
            : colors.borderStrong);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: border, width: 1.5),
          ),
          child: Row(
            children: [
              Icon(widget.icon, size: 18, color: widget.accentColor),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  widget.title,
                  style: NotionTheme.inter(
                    size: 14,
                    weight: FontWeight.w500,
                    color:
                        widget.destructive ? colors.danger : colors.textPrimary,
                    height: 1.25,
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
