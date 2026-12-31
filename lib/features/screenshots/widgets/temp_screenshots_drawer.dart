import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../core/constants.dart';
import '../../vault/theme/notion_theme.dart';
import '../../vault/vault_providers.dart';
import '../screenshot_providers.dart';

/// Opens the Linux-only Temp Screenshots grid modal styled like Ubuntu Files:
/// clean thumbnails with filenames below and a single hover "Keep permanently"
/// icon that moves a shot from the RAM buffer to `~/Pictures/Screenshots/`.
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
    if (_busyPath != null) return;
    setState(() => _busyPath = file.path);
    try {
      final dest =
          await ref.read(screenshotImportServiceProvider).keepPermanently(file);
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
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

  void _openPreview(File file) {
    showDialog<void>(
      context: context,
      builder: (previewContext) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        backgroundColor: Colors.black,
        child: Stack(
          children: [
            InteractiveViewer(
              minScale: 0.25,
              maxScale: 5.0,
              child: Center(child: Image.file(file, fit: BoxFit.contain)),
            ),
            Positioned(
              top: 10,
              left: 16,
              right: 10,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      p.basename(file.path),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NotionTheme.inter(
                        size: 14,
                        weight: FontWeight.w500,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                    onPressed: () => Navigator.of(previewContext).pop(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    final enabled = ref.watch(tempScreenshotsEnabledProvider).value ?? true;

    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760, maxHeight: 560),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 16, 12, 14),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Icon(
                    Icons.photo_library_outlined,
                    size: 21,
                    color: colors.textPrimary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Temp Screenshots',
                      style: NotionTheme.inter(
                        size: 17,
                        weight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  Tooltip(
                    message: enabled
                        ? 'Turn off Temp Screenshots (re-enable in Settings)'
                        : 'Turn on Temp Screenshots',
                    child: SizedBox(
                      height: 30,
                      child: FittedBox(
                        child: Switch(
                          key: const Key('temp_screenshots_drawer_toggle'),
                          mouseCursor: SystemMouseCursors.click,
                          value: enabled,
                          activeThumbColor: Colors.white,
                          activeTrackColor: colors.accent,
                          inactiveThumbColor: Colors.white,
                          inactiveTrackColor: colors.borderStrong,
                          trackOutlineColor:
                              WidgetStateProperty.all(Colors.transparent),
                          onChanged: (value) async {
                            await ref.read(vaultDaoProvider).setSetting(
                                  SettingKey.tempScreenshotsEnabled,
                                  value ? 'true' : 'false',
                                );
                            if (value && mounted) {
                              await _refresh();
                            }
                          },
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: 'Refresh',
                    onPressed: enabled ? _refresh : null,
                    icon: Icon(
                      Icons.refresh_rounded,
                      size: 19,
                      color: colors.textSecondary,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(
                      Icons.close_rounded,
                      size: 19,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Divider(color: colors.border, height: 1),
            Expanded(
              child: !enabled
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.visibility_off_outlined,
                              size: 36,
                              color: colors.iconMuted,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'Temp screenshots turned off',
                              style: NotionTheme.inter(
                                size: 14.5,
                                weight: FontWeight.w500,
                                color: colors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'You can turn it back on in Settings → Diagnostics & Backup.',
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
                  : _loading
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
                                Icon(
                                  Icons.screenshot_monitor_outlined,
                                  size: 36,
                                  color: colors.iconMuted,
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  'No temporary screenshots',
                                  style: NotionTheme.inter(
                                    size: 14.5,
                                    weight: FontWeight.w500,
                                    color: colors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : GridView.builder(
                          padding: const EdgeInsets.all(20),
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 128,
                            mainAxisSpacing: 14,
                            crossAxisSpacing: 12,
                            childAspectRatio: 0.9,
                          ),
                          itemCount: _files.length,
                          itemBuilder: (context, index) {
                            final file = _files[index];
                            return _ScreenshotGridTile(
                              key: Key('shot_tile_$index'),
                              keepButtonKey: Key('shot_keep_$index'),
                              file: file,
                              busy: _busyPath == file.path,
                              onOpen: () => _openPreview(file),
                              onKeepPermanently: () => _keepPermanently(file),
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

class _ScreenshotGridTile extends StatefulWidget {
  final Key keepButtonKey;
  final File file;
  final bool busy;
  final VoidCallback onOpen;
  final VoidCallback onKeepPermanently;

  const _ScreenshotGridTile({
    super.key,
    required this.keepButtonKey,
    required this.file,
    required this.busy,
    required this.onOpen,
    required this.onKeepPermanently,
  });

  @override
  State<_ScreenshotGridTile> createState() => _ScreenshotGridTileState();
}

class _ScreenshotGridTileState extends State<_ScreenshotGridTile> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    final name = p.basename(widget.file.path);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onOpen,
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _hover ? colors.surfaceHover : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Expanded(
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: Image.file(
                        widget.file,
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => Icon(
                          Icons.broken_image_outlined,
                          size: 28,
                          color: colors.iconMuted,
                        ),
                      ),
                    ),
                    Positioned(
                      top: -2,
                      right: -2,
                      child: AnimatedOpacity(
                        opacity: (_hover || widget.busy) ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 110),
                        child: Tooltip(
                          message: 'Keep permanently',
                          child: InkWell(
                            key: widget.keepButtonKey,
                            mouseCursor: SystemMouseCursors.click,
                            borderRadius: BorderRadius.circular(6),
                            onTap:
                                widget.busy ? null : widget.onKeepPermanently,
                            child: Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.72),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              alignment: Alignment.center,
                              child: Icon(
                                Icons.bookmark_add_outlined,
                                size: 14,
                                color: widget.busy
                                    ? Colors.white54
                                    : Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                name,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: NotionTheme.inter(
                  size: 12,
                  weight: FontWeight.w400,
                  color: colors.textPrimary,
                  height: 1.25,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
