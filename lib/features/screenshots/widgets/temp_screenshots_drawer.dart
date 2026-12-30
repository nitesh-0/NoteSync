import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../core/utils/file_utils.dart';
import '../../vault/theme/notion_theme.dart';
import '../../vault/vault_providers.dart';
import '../screenshot_providers.dart';

/// Opens the Linux-only Temp Screenshots drawer modal listing ephemeral PNGs
/// from `/tmp/ephemeral_screenshots/` with one-click promote/delete actions.
Future<void> showTempScreenshotsDrawer(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (context) => const _TempScreenshotsDialog(),
  );
}

class _TempScreenshotsDialog extends ConsumerStatefulWidget {
  const _TempScreenshotsDialog();

  @override
  ConsumerState<_TempScreenshotsDialog> createState() =>
      _TempScreenshotsDialogState();
}

class _TempScreenshotsDialogState
    extends ConsumerState<_TempScreenshotsDialog> {
  List<File> _files = const [];
  bool _loading = true;
  String? _busyPath;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    final list =
        await ref.read(screenshotImportServiceProvider).listTempScreenshots();
    if (!mounted) return;
    setState(() {
      _files = list;
      _loading = false;
    });
  }

  Future<void> _keepPermanently(File file) async {
    setState(() => _busyPath = file.path);
    try {
      final dest =
          await ref.read(screenshotImportServiceProvider).keepPermanently(file);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Saved permanently: ${p.basename(dest.path)}')),
        );
      }
      await _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to keep screenshot: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busyPath = null);
    }
  }

  Future<void> _syncToVault(File file) async {
    setState(() => _busyPath = file.path);
    try {
      final item = await ref
          .read(screenshotImportServiceProvider)
          .importScreenshotToVault(file.path);
      if (item.parentId != null) {
        ref.read(expandedFoldersProvider.notifier).expand(item.parentId!);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Added "${item.name}" to /Screenshots for sync.'),
          ),
        );
      }
      await _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Import failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busyPath = null);
    }
  }

  Future<void> _deleteNow(File file) async {
    setState(() => _busyPath = file.path);
    try {
      await ref
          .read(screenshotImportServiceProvider)
          .deleteTempScreenshot(file);
      await _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Delete failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busyPath = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;

    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680, maxHeight: 580),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 18, 12, 14),
              child: Row(
                children: [
                  Icon(Icons.photo_library_outlined,
                      size: 20, color: colors.textPrimary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Temp Screenshots',
                          style: NotionTheme.inter(
                            size: 17,
                            weight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                        Text(
                          '/tmp/ephemeral_screenshots/ — auto-deleted on reboot or after 24h',
                          style: NotionTheme.inter(
                            size: 12,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Refresh',
                    onPressed: _refresh,
                    icon: Icon(Icons.refresh_rounded,
                        size: 18, color: colors.textSecondary),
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
              child: _loading
                  ? const Center(
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : _files.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(28),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.screenshot_monitor_outlined,
                                    size: 34, color: colors.iconMuted),
                                const SizedBox(height: 10),
                                Text(
                                  'No temporary screenshots',
                                  style: NotionTheme.inter(
                                    size: 14.5,
                                    weight: FontWeight.w500,
                                    color: colors.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Run scripts/ubuntu/capture_ephemeral.sh to capture an auto-expiring screenshot.',
                                  textAlign: TextAlign.center,
                                  style: NotionTheme.inter(
                                    size: 12.5,
                                    color: colors.textTertiary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.all(16),
                          itemCount: _files.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final file = _files[index];
                            final busy = _busyPath == file.path;
                            final stat = file.statSync();
                            return Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: colors.calloutBg,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: colors.border),
                              ),
                              child: Row(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(6),
                                    child: Image.file(
                                      file,
                                      width: 84,
                                      height: 60,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) => Container(
                                        width: 84,
                                        height: 60,
                                        color: colors.surfaceHover,
                                        child: Icon(
                                          Icons.broken_image_outlined,
                                          color: colors.iconMuted,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          p.basename(file.path),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: NotionTheme.inter(
                                            size: 13.5,
                                            weight: FontWeight.w500,
                                            color: colors.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${formatBytes(stat.size)} • ${formatUpdatedAt(stat.modified.millisecondsSinceEpoch)}',
                                          style: NotionTheme.inter(
                                            size: 12,
                                            color: colors.textTertiary,
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 6,
                                          children: [
                                            OutlinedButton.icon(
                                              key: Key('shot_keep_$index'),
                                              style: OutlinedButton.styleFrom(
                                                visualDensity:
                                                    VisualDensity.compact,
                                              ),
                                              icon: const Icon(
                                                Icons.bookmark_add_outlined,
                                                size: 14,
                                              ),
                                              label: const Text('Keep Permanently'),
                                              onPressed: busy
                                                  ? null
                                                  : () => _keepPermanently(file),
                                            ),
                                            FilledButton.icon(
                                              key: Key('shot_sync_$index'),
                                              style: FilledButton.styleFrom(
                                                visualDensity:
                                                    VisualDensity.compact,
                                              ),
                                              icon: const Icon(
                                                Icons.sync_rounded,
                                                size: 14,
                                              ),
                                              label: const Text(
                                                'Save & Sync to Phone',
                                              ),
                                              onPressed: busy
                                                  ? null
                                                  : () => _syncToVault(file),
                                            ),
                                            TextButton.icon(
                                              key: Key('shot_delete_$index'),
                                              style: TextButton.styleFrom(
                                                visualDensity:
                                                    VisualDensity.compact,
                                                foregroundColor: colors.danger,
                                              ),
                                              icon: const Icon(
                                                Icons.delete_outline_rounded,
                                                size: 14,
                                              ),
                                              label: const Text('Delete Now'),
                                              onPressed: busy
                                                  ? null
                                                  : () => _deleteNow(file),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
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
