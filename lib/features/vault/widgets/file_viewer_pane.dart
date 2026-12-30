import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/app_database.dart';
import '../../../core/utils/file_utils.dart';
import '../theme/notion_theme.dart';
import '../vault_providers.dart';

/// Notion-style standalone viewer for imported images, PDFs, and arbitrary files.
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
          final horizontalPadding = constraints.maxWidth > 900 ? 64.0 : 24.0;
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              horizontalPadding,
              48,
              horizontalPadding,
              96,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: isImage ? 860 : 680),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (parentItem != null) ...[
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
                              padding: const EdgeInsets.only(bottom: 16),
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
                    ],
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: colors.calloutBg,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: colors.border),
                          ),
                          alignment: Alignment.center,
                          child: Icon(
                            isImage
                                ? Icons.image_outlined
                                : isPdfMimeType(item.mimeType)
                                    ? Icons.picture_as_pdf_outlined
                                    : Icons.insert_drive_file_outlined,
                            size: 22,
                            color: colors.textSecondary,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.name,
                                style: NotionTheme.inter(
                                  size: 28,
                                  weight: FontWeight.w700,
                                  height: 1.2,
                                  letterSpacing: -0.5,
                                  color: colors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${item.mimeType ?? 'application/octet-stream'} • ${formatBytes(item.sizeBytes)} • Updated ${formatUpdatedAt(item.updatedAt)}',
                                style: NotionTheme.inter(
                                  size: 13,
                                  color: colors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        _NotionOutlineButton(
                          key: const Key('open_externally_btn'),
                          icon: Icons.open_in_new_rounded,
                          label: 'Open externally',
                          onTap: () => _openExternally(context, ref),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    Divider(color: colors.border, height: 1),
                    const SizedBox(height: 24),
                    if (isImage)
                      _ImageSurface(file: blobFile)
                    else
                      _FileMetadataPanel(
                        item: item,
                        onOpenExternally: () => _openExternally(context, ref),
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

class _ImageSurface extends StatelessWidget {
  final File? file;
  const _ImageSurface({required this.file});

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    if (file == null) {
      return Container(
        height: 200,
        decoration: BoxDecoration(
          color: colors.calloutBg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: colors.border),
        ),
        alignment: Alignment.center,
        child: Text(
          'Image file is missing locally.',
          style: NotionTheme.inter(size: 14, color: colors.textSecondary),
        ),
      );
    }

    return Container(
      constraints: const BoxConstraints(maxHeight: 620),
      decoration: BoxDecoration(
        color: colors.calloutBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.border),
      ),
      clipBehavior: Clip.antiAlias,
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
    );
  }
}

class _FileMetadataPanel extends StatelessWidget {
  final VaultItem item;
  final VoidCallback onOpenExternally;

  const _FileMetadataPanel({
    required this.item,
    required this.onOpenExternally,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    final fullHash = item.blobHash ?? '';

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: colors.calloutBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PropRow(label: 'Type', value: item.mimeType ?? 'application/octet-stream'),
          _PropRow(label: 'Size', value: formatBytes(item.sizeBytes)),
          _PropRow(label: 'Version', value: 'v${item.version}'),
          _PropRow(label: 'Updated', value: formatUpdatedAt(item.updatedAt)),
          _PropRow(
            label: 'SHA-256',
            value: shortHash(fullHash, length: 20),
            monospace: true,
            trailing: fullHash.isNotEmpty
                ? InkWell(
                    borderRadius: BorderRadius.circular(5),
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: fullHash));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('SHA-256 hash copied')),
                      );
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(Icons.copy_rounded,
                          size: 15, color: colors.textSecondary),
                    ),
                  )
                : null,
          ),
          const SizedBox(height: 18),
          Align(
            alignment: Alignment.centerLeft,
            child: _NotionOutlineButton(
              icon: Icons.open_in_new_rounded,
              label: 'Open with default app',
              onTap: onOpenExternally,
            ),
          ),
        ],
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
            width: 96,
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
              maxLines: 1,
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

class _NotionOutlineButton extends StatefulWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _NotionOutlineButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  State<_NotionOutlineButton> createState() => _NotionOutlineButtonState();
}

class _NotionOutlineButtonState extends State<_NotionOutlineButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: _hover ? colors.surfaceHover : colors.canvas,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(color: colors.borderStrong),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(widget.icon, size: 15, color: colors.textPrimary),
              const SizedBox(width: 6),
              Text(
                widget.label,
                style: NotionTheme.inter(
                  size: 13,
                  weight: FontWeight.w500,
                  color: colors.textPrimary,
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
