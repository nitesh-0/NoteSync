import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants.dart';
import '../../../core/storage/app_database.dart';
import '../../../core/utils/file_utils.dart';
import '../../vault/theme/notion_theme.dart';
import '../../vault/vault_providers.dart';
import '../delete_flow_providers.dart';

/// Opens the Pending Sync Queue Inspector modal displaying all `pending` and
/// `acked` rows in `command_queue`.
Future<void> showSyncQueueInspectorModal(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (context) => const _SyncQueueInspectorDialog(),
  );
}

class _SyncQueueInspectorDialog extends ConsumerWidget {
  const _SyncQueueInspectorDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.notion;
    final commandsAsync = ref.watch(commandQueueStreamProvider);
    final itemsAsync = ref.watch(allItemsProvider);
    final itemNames = {
      for (final item in itemsAsync.value ?? const <VaultItem>[])
        item.id: displayPageTitle(
          item.name,
          isNote: item.type == ItemType.note,
        ),
    };

    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620, maxHeight: 520),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 18, 12, 14),
              child: Row(
                children: [
                  Icon(Icons.queue_outlined, size: 20, color: colors.textPrimary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Pending Sync Queue',
                          style: NotionTheme.inter(
                            size: 17,
                            weight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                        Text(
                          'Persistent command_queue entries executed before manifest diff',
                          style: NotionTheme.inter(
                            size: 12,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close_rounded,
                        size: 19, color: colors.textSecondary),
                  ),
                ],
              ),
            ),
            Divider(color: colors.border, height: 1),
            Expanded(
              child: commandsAsync.when(
                loading: () => const Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
                error: (err, _) => Center(
                  child: Text(
                    'Failed to load queue: $err',
                    style: NotionTheme.inter(size: 13.5, color: colors.danger),
                  ),
                ),
                data: (commands) {
                  if (commands.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.check_circle_outline_rounded,
                                size: 32, color: colors.iconMuted),
                            const SizedBox(height: 10),
                            Text(
                              'Command queue is empty',
                              style: NotionTheme.inter(
                                size: 14.5,
                                weight: FontWeight.w500,
                                color: colors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '3-way delete actions will appear here until synced and acknowledged.',
                              textAlign: TextAlign.center,
                              style: NotionTheme.inter(
                                size: 12.5,
                                color: colors.textTertiary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  final pending = commands
                      .where((c) => c.status == CommandStatus.pending)
                      .length;
                  final acked = commands.length - pending;

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(22, 10, 22, 8),
                        child: Row(
                          children: [
                            _CountPill(
                              label: '$pending pending',
                              color: pending > 0
                                  ? colors.accent
                                  : colors.textSecondary,
                            ),
                            const SizedBox(width: 8),
                            _CountPill(
                              label: '$acked acked',
                              color: colors.success,
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                          itemCount: commands.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 6),
                          itemBuilder: (context, index) {
                            final cmd = commands[index];
                            final isPending =
                                cmd.status == CommandStatus.pending;
                            final isDelete =
                                cmd.action == CommandAction.deleteLocal;
                            final itemName = itemNames[cmd.itemId];

                            return Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: colors.calloutBg,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: colors.border),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    isDelete
                                        ? Icons.delete_outline_rounded
                                        : Icons.visibility_off_outlined,
                                    size: 18,
                                    color: isDelete
                                        ? colors.danger
                                        : colors.textSecondary,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                cmd.action,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontFamily: 'monospace',
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: colors.textPrimary,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Text(
                                              '→ ${cmd.targetDevice}',
                                              style: NotionTheme.inter(
                                                size: 12,
                                                weight: FontWeight.w500,
                                                color: colors.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${itemName != null ? '"$itemName" • ' : ''}id ${shortHash(cmd.itemId, length: 8)} • ${formatUpdatedAt(cmd.createdAt)}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: NotionTheme.inter(
                                            size: 11.5,
                                            color: colors.textTertiary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  _CountPill(
                                    label: cmd.status,
                                    color: isPending
                                        ? colors.accent
                                        : colors.success,
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CountPill extends StatelessWidget {
  final String label;
  final Color color;

  const _CountPill({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: NotionTheme.inter(
          size: 11.5,
          weight: FontWeight.w600,
          color: color,
          height: 1.15,
        ),
      ),
    );
  }
}
