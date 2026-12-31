import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../../core/storage/app_database.dart';
import '../../../core/utils/file_utils.dart';
import '../theme/notion_theme.dart';
import '../vault_providers.dart';

/// Notion-style standalone viewer for imported PDFs, images, and arbitrary files.
///
/// Main page stays minimal: back link, title row with icon-only Info and Open
/// Externally actions on the right, and the document itself filling the view.
class FileViewerPane extends ConsumerWidget {
  final VaultItem item;

  const FileViewerPane({
    super.key,
    required this.item,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.notion;
    final allItems = ref.watch(allItemsProvider).value ?? const <VaultItem>[];
    VaultItem? parentItem;
    if (item.parentId != null) {
      for (final row in allItems) {
        if (row.id == item.parentId) {
          parentItem = row;
          break;
        }
      }
    }
    final storage = ref.watch(blobStorageProvider);
    final isImage = isImageMimeType(item.mimeType);
    final isPdf = isPdfMimeType(item.mimeType);

    File? blobFile;
    if (item.blobHash != null && item.blobHash!.isNotEmpty) {
      try {
        blobFile = storage.getBlobFile(item.blobHash!);
      } catch (_) {}
    }

    return ColoredBox(
      color: colors.canvas,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 760;
          final horizontalPadding = isWide ? 36.0 : 16.0;
          final maxWidth = (isPdf || isImage) ? 1040.0 : 980.0;

          return Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  horizontalPadding,
                  isWide ? 24 : 14,
                  horizontalPadding,
                  isWide ? 16 : 10,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (parentItem != null)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: GestureDetector(
                            key: const Key('file_back_to_parent_btn'),
                            onTap: () {
                              if (parentItem!.type == 'folder') {
                                ref
                                    .read(selectedFolderIdProvider.notifier)
                                    .select(parentItem.id);
                                ref
                                    .read(selectedItemIdProvider.notifier)
                                    .select(null);
                              } else {
                                ref
                                    .read(selectedFolderIdProvider.notifier)
                                    .select(null);
                                ref
                                    .read(selectedItemIdProvider.notifier)
                                    .select(parentItem.id);
                              }
                            },
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.arrow_back_rounded,
                                    size: 15,
                                    color: colors.textSecondary,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    'Back to ${displayPageTitle(parentItem.name, isNote: parentItem.type == 'note')}',
                                    style: NotionTheme.inter(
                                      size: 13,
                                      weight: FontWeight.w500,
                                      color: colors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    // Minimal title row: icon + title + Info & Open Externally icon buttons
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Icon(
                          isImage
                              ? Icons.image_outlined
                              : isPdf
                                  ? Icons.picture_as_pdf_outlined
                                  : Icons.insert_drive_file_outlined,
                          size: 20,
                          color: colors.textSecondary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: NotionTheme.inter(
                              size: isWide ? 22 : 18,
                              weight: FontWeight.w700,
                              height: 1.2,
                              letterSpacing: -0.4,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _HeaderIconButton(
                          key: const Key('file_info_btn'),
                          tooltip: 'File details',
                          icon: Icons.info_outline_rounded,
                          onTap: () => _showDetailsDialog(context),
                        ),
                        const SizedBox(width: 4),
                        _HeaderIconButton(
                          key: const Key('open_externally_btn'),
                          tooltip: 'Open externally',
                          icon: Icons.open_in_new_rounded,
                          onTap: () => _openExternally(context, ref),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Divider(color: colors.border, height: 1),
                    const SizedBox(height: 12),
                    Expanded(
                      child: isPdf
                          ? _PdfSurface(file: blobFile)
                          : isImage
                              ? _ImageSurface(file: blobFile)
                              : _UnsupportedPreviewSurface(
                                  item: item,
                                  onOpenExternally: () =>
                                      _openExternally(context, ref),
                                ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _showDetailsDialog(BuildContext context) {
    final colors = context.notion;
    final fullHash = item.blobHash ?? '';
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 18,
                      color: colors.textSecondary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'File details',
                        style: NotionTheme.inter(
                          size: 16,
                          weight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      icon: Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Divider(color: colors.border, height: 1),
                const SizedBox(height: 12),
                _PropRow(label: 'Name', value: item.name),
                _PropRow(
                  label: 'Type',
                  value: item.mimeType ?? 'application/octet-stream',
                ),
                _PropRow(label: 'Size', value: formatBytes(item.sizeBytes)),
                _PropRow(label: 'Version', value: 'v${item.version}'),
                _PropRow(
                  label: 'Updated',
                  value: formatUpdatedAt(item.updatedAt),
                ),
                _PropRow(
                  label: 'SHA-256',
                  value: shortHash(fullHash, length: 20),
                  monospace: true,
                  trailing: fullHash.isNotEmpty
                      ? MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(5),
                            onTap: () {
                              Clipboard.setData(ClipboardData(text: fullHash));
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('SHA-256 hash copied'),
                                ),
                              );
                            },
                            child: Padding(
                              padding: const EdgeInsets.all(4),
                              child: Icon(
                                Icons.copy_rounded,
                                size: 15,
                                color: colors.textSecondary,
                              ),
                            ),
                          ),
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openExternally(BuildContext context, WidgetRef ref) async {
    try {
      final errorMessage = await ref.read(openExternalCallbackProvider)(item);
      if (errorMessage != null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(errorMessage)),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to open file: $e')),
        );
      }
    }
  }
}

class _PdfSurface extends StatefulWidget {
  final File? file;
  const _PdfSurface({required this.file});

  @override
  State<_PdfSurface> createState() => _PdfSurfaceState();
}

class _PdfSurfaceState extends State<_PdfSurface> {
  final PdfViewerController _controller = PdfViewerController();
  double _zoomRatio = 1.0;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onControllerChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted || !_controller.isReady) return;
    final fit = _controller.alternativeFitScale ?? _controller.minScale;
    final ratio = fit > 0 ? (_controller.currentZoom / fit) : 1.0;
    if ((ratio - _zoomRatio).abs() > 0.01) {
      setState(() => _zoomRatio = ratio);
    }
  }

  Future<void> _zoomIn() async {
    if (!_controller.isReady) return;
    await _controller.zoomUp();
  }

  Future<void> _zoomOut() async {
    if (!_controller.isReady) return;
    await _controller.zoomDown();
  }

  Future<void> _resetZoom() async {
    if (!_controller.isReady) return;
    final fit = _controller.alternativeFitScale ?? _controller.minScale;
    await _controller.setZoom(_controller.centerPosition, fit);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    final file = widget.file;
    if (file == null || !file.existsSync()) {
      return Center(
        child: Text(
          'PDF file is missing locally.',
          style: NotionTheme.inter(size: 14, color: colors.textSecondary),
        ),
      );
    }

    return Stack(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: RepaintBoundary(
            child: PdfViewer.file(
              file.path,
              controller: _controller,
              useProgressiveLoading: true,
              params: PdfViewerParams(
                backgroundColor: colors.canvas,
                // Zero-blur hairline border avoids expensive per-frame
                // Gaussian blur repaints during fast scrolling.
                pageDropShadow: const BoxShadow(
                  color: Colors.black12,
                  blurRadius: 0,
                  spreadRadius: 1,
                ),
                maxImageBytesCachedOnMemory: 120 * 1024 * 1024,
                scrollPhysics: const ClampingScrollPhysics(),
                scrollByMouseWheel: 1.0,
                loadingBannerBuilder: (context, bytesDownloaded, totalBytes) {
                  return const Center(
                    child: SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  );
                },
                errorBannerBuilder:
                    (context, error, stackTrace, documentRef) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Unable to render PDF in-app: $error',
                        textAlign: TextAlign.center,
                        style: NotionTheme.inter(size: 14, color: colors.danger),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        // Quiet floating in-place zoom toolbar
        Positioned(
          right: 12,
          bottom: 12,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            decoration: BoxDecoration(
              color: colors.canvas.withValues(alpha: 0.94),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: colors.borderStrong),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ZoomIconBtn(
                  key: const Key('pdf_zoom_out_btn'),
                  tooltip: 'Zoom out',
                  icon: Icons.remove_rounded,
                  onTap: _zoomOut,
                ),
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Tooltip(
                    message: 'Reset zoom (fit)',
                    child: GestureDetector(
                      key: const Key('pdf_zoom_reset_btn'),
                      onTap: _resetZoom,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Text(
                          '${(_zoomRatio * 100).round()}%',
                          style: NotionTheme.inter(
                            size: 12,
                            weight: FontWeight.w500,
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                _ZoomIconBtn(
                  key: const Key('pdf_zoom_in_btn'),
                  tooltip: 'Zoom in',
                  icon: Icons.add_rounded,
                  onTap: _zoomIn,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ZoomIconBtn extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;

  const _ZoomIconBtn({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Icon(icon, size: 16, color: colors.textPrimary),
          ),
        ),
      ),
    );
  }
}

class _ImageSurface extends StatelessWidget {
  final File? file;
  const _ImageSurface({required this.file});

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    if (file == null || !file!.existsSync()) {
      return Center(
        child: Text(
          'Image file is missing locally.',
          style: NotionTheme.inter(size: 14, color: colors.textSecondary),
        ),
      );
    }

    return Center(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: InteractiveViewer(
          minScale: 0.25,
          maxScale: 5.0,
          child: Image.file(
            file!,
            fit: BoxFit.contain,
            errorBuilder: (_, err, _) => Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'Unable to decode image: $err',
                style: NotionTheme.inter(size: 14, color: colors.danger),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _UnsupportedPreviewSurface extends StatelessWidget {
  final VaultItem item;
  final VoidCallback onOpenExternally;

  const _UnsupportedPreviewSurface({
    required this.item,
    required this.onOpenExternally,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.insert_drive_file_outlined,
            size: 40,
            color: colors.textTertiary,
          ),
          const SizedBox(height: 12),
          Text(
            'Preview unavailable for this file type.',
            style: NotionTheme.inter(size: 14, color: colors.textSecondary),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: onOpenExternally,
            icon: const Icon(Icons.open_in_new_rounded, size: 15),
            label: const Text('Open externally'),
          ),
        ],
      ),
    );
  }
}

class _HeaderIconButton extends StatefulWidget {
  final String tooltip;
  final IconData icon;
  final VoidCallback onTap;

  const _HeaderIconButton({
    super.key,
    required this.tooltip,
    required this.icon,
    required this.onTap,
  });

  @override
  State<_HeaderIconButton> createState() => _HeaderIconButtonState();
}

class _HeaderIconButtonState extends State<_HeaderIconButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Tooltip(
        message: widget.tooltip,
        child: GestureDetector(
          onTap: widget.onTap,
          child: Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: _hover ? colors.surfaceHover : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
            ),
            alignment: Alignment.center,
            child: Icon(widget.icon, size: 18, color: colors.textSecondary),
          ),
        ),
      ),
    );
  }
}

class _PropRow extends StatelessWidget {
  final String label;
  final String value;
  final bool monospace;
  final Widget? trailing;

  const _PropRow({
    required this.label,
    required this.value,
    this.monospace = false,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 84,
            child: Text(
              label,
              style: NotionTheme.inter(
                size: 13,
                weight: FontWeight.w500,
                color: colors.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: monospace ? 'monospace' : NotionTheme.fontFamily,
                fontSize: monospace ? 12.5 : 13.5,
                color: colors.textPrimary,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}
