import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants.dart';
import '../../../core/storage/app_database.dart';
import '../../../core/utils/file_utils.dart';
import '../../delete_flow/delete_flow_ui.dart';
import '../theme/notion_theme.dart';
import '../vault_providers.dart';
import 'vault_dialogs.dart';

enum _DirRowAction { rename, move, reEnableSync, delete }

/// Centered Notion-style workspace / folder directory page.
/// Displays the editable folder title, inline creation triggers, and sub-pages
/// right in the middle of the canvas.
class NotionDirectoryPage extends ConsumerStatefulWidget {
  final List<VaultItem> allItems;
  final VaultItem? folder;

  const NotionDirectoryPage({
    super.key,
    required this.allItems,
    required this.folder,
  });

  @override
  ConsumerState<NotionDirectoryPage> createState() =>
      _NotionDirectoryPageState();
}

class _NotionDirectoryPageState extends ConsumerState<NotionDirectoryPage> {
  final TextEditingController _titleController = TextEditingController();
  final FocusNode _titleFocus = FocusNode();
  Timer? _renameTimer;
  String? _activeFolderId;
  String? _lastSavedTitle;
  late final _vaultService = ref.read(vaultServiceProvider);

  @override
  void initState() {
    super.initState();
    _syncFromWidget();
  }

  @override
  void didUpdateWidget(covariant NotionDirectoryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.folder?.id != widget.folder?.id) {
      unawaited(_flushTitle());
      _syncFromWidget();
    } else if (widget.folder != null &&
        widget.folder!.name != _lastSavedTitle &&
        !_titleFocus.hasFocus) {
      _titleController.text = widget.folder!.name;
      _lastSavedTitle = widget.folder!.name;
    }
  }

  @override
  void dispose() {
    _renameTimer?.cancel();
    unawaited(_flushTitle());
    _titleController.dispose();
    _titleFocus.dispose();
    super.dispose();
  }

  void _syncFromWidget() {
    final folder = widget.folder;
    _activeFolderId = folder?.id;
    _lastSavedTitle = folder?.name;
    _titleController.text = folder?.name ?? '';

    if (folder != null &&
        ref.read(autoFocusTitleItemIdProvider) == folder.id) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _activeFolderId != folder.id) return;
        ref.read(autoFocusTitleItemIdProvider.notifier).clearIfMatches(folder.id);
        _titleFocus.requestFocus();
        _titleController.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _titleController.text.length,
        );
      });
    }
  }

  void _onTitleChanged(String value) {
    if (_activeFolderId == null) return;
    _renameTimer?.cancel();
    _renameTimer = Timer(const Duration(milliseconds: 500), () {
      unawaited(_flushTitle());
    });
  }

  Future<void> _flushTitle() async {
    _renameTimer?.cancel();
    final folderId = _activeFolderId;
    if (folderId == null) return;
    final trimmed = _titleController.text.trim();
    if (trimmed.isEmpty || trimmed == _lastSavedTitle) return;
    _lastSavedTitle = trimmed;
    try {
      await _vaultService.renameItem(folderId, trimmed);
    } catch (_) {
      // Keep UI responsive; next edit will retry.
    }
  }

  Future<void> _createPage() async {
    await _flushTitle();
    final page = await ref
        .read(vaultServiceProvider)
        .createUntitledPage(parentId: widget.folder?.id);
    if (widget.folder != null) {
      ref.read(expandedFoldersProvider.notifier).expand(widget.folder!.id);
    }
    ref.read(autoFocusTitleItemIdProvider.notifier).request(page.id);
    ref.read(selectedFolderIdProvider.notifier).select(widget.folder?.id);
    ref.read(selectedItemIdProvider.notifier).select(page.id);
  }

  Future<void> _createFolder() async {
    await _flushTitle();
    final folder = await ref
        .read(vaultServiceProvider)
        .createUntitledFolder(parentId: widget.folder?.id);
    if (widget.folder != null) {
      ref.read(expandedFoldersProvider.notifier).expand(widget.folder!.id);
    }
    ref.read(autoFocusTitleItemIdProvider.notifier).request(folder.id);
    ref.read(selectedFolderIdProvider.notifier).select(folder.id);
    ref.read(selectedItemIdProvider.notifier).select(null);
  }

  Future<void> _importFile({bool imagesOnly = false}) async {
    await _flushTitle();
    try {
      final importer = ref.read(fileImportServiceProvider);
      final imported = imagesOnly
          ? await importer.pickAndImportImage(parentId: widget.folder?.id)
          : await importer.pickAndImportFile(parentId: widget.folder?.id);
      if (imported == null) return;
      if (widget.folder != null) {
        ref.read(expandedFoldersProvider.notifier).expand(widget.folder!.id);
      }
      ref.read(selectedFolderIdProvider.notifier).select(widget.folder?.id);
      ref.read(selectedItemIdProvider.notifier).select(imported.id);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Import failed: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    final folder = widget.folder;
    final children = widget.allItems
        .where((item) => item.parentId == folder?.id)
        .toList();

    return ColoredBox(
      color: colors.canvas,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final horizontalPadding = constraints.maxWidth > 900 ? 64.0 : 24.0;
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              horizontalPadding,
              56,
              horizontalPadding,
              96,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Subtle page icon marker
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: colors.calloutBg,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: colors.border),
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          folder == null
                              ? Icons.menu_book_outlined
                              : Icons.folder_outlined,
                          size: 24,
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),

                    // Big Notion title right in the center of the screen
                    if (folder == null) ...[
                      Text(
                        'LocalVault',
                        style: NotionTheme.inter(
                          size: 38,
                          weight: FontWeight.w700,
                          height: 1.15,
                          letterSpacing: -0.9,
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Private, offline-first pages and files — synced cleanly over your local network.',
                        style: NotionTheme.inter(
                          size: 15,
                          weight: FontWeight.w400,
                          height: 1.5,
                          color: colors.textSecondary,
                        ),
                      ),
                    ] else
                      TextField(
                        key: const Key('folder_title_field'),
                        controller: _titleController,
                        focusNode: _titleFocus,
                        onChanged: _onTitleChanged,
                        onSubmitted: (_) => unawaited(_flushTitle()),
                        style: NotionTheme.inter(
                          size: 38,
                          weight: FontWeight.w700,
                          height: 1.15,
                          letterSpacing: -0.9,
                          color: colors.textPrimary,
                        ),
                        decoration: InputDecoration(
                          hintText: 'Untitled folder',
                          hintStyle: NotionTheme.inter(
                            size: 38,
                            weight: FontWeight.w700,
                            height: 1.15,
                            letterSpacing: -0.9,
                            color: colors.textTertiary,
                          ),
                          border: InputBorder.none,
                          isCollapsed: true,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),

                    const SizedBox(height: 22),

                    // Inline Notion ghost action chips
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _InlineChipButton(
                          key: const Key('dir_new_page_btn'),
                          icon: Icons.add_rounded,
                          label: 'New page',
                          onTap: _createPage,
                        ),
                        _InlineChipButton(
                          key: const Key('dir_new_folder_btn'),
                          icon: Icons.create_new_folder_outlined,
                          label: 'New folder',
                          onTap: _createFolder,
                        ),
                        _InlineChipButton(
                          key: const Key('dir_import_image_btn'),
                          icon: Icons.image_outlined,
                          label: 'Import image',
                          onTap: () => _importFile(imagesOnly: true),
                        ),
                        _InlineChipButton(
                          key: const Key('dir_import_file_btn'),
                          icon: Icons.attach_file_rounded,
                          label: 'Import file',
                          onTap: () => _importFile(imagesOnly: false),
                        ),
                      ],
                    ),

                    const SizedBox(height: 28),
                    Divider(color: colors.border, height: 1),
                    const SizedBox(height: 8),

                    if (children.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 44),
                        child: Column(
                          children: [
                            Text(
                              folder == null
                                  ? 'Start writing your first page'
                                  : 'This folder is empty',
                              style: NotionTheme.inter(
                                size: 15,
                                weight: FontWeight.w500,
                                color: colors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Click "New page" above to open a blank free-text canvas, or import an image or file.',
                              textAlign: TextAlign.center,
                              style: NotionTheme.inter(
                                size: 13.5,
                                color: colors.textTertiary,
                              ),
                            ),
                          ],
                        ),
                      )
                    else ...[
                      for (final item in children)
                        _DirectoryRow(
                          item: item,
                          allItems: widget.allItems,
                          onTap: () async {
                            await _flushTitle();
                            if (item.type == ItemType.folder) {
                              ref
                                  .read(expandedFoldersProvider.notifier)
                                  .expand(item.id);
                              ref
                                  .read(selectedFolderIdProvider.notifier)
                                  .select(item.id);
                              ref
                                  .read(selectedItemIdProvider.notifier)
                                  .select(null);
                            } else {
                              ref
                                  .read(selectedFolderIdProvider.notifier)
                                  .select(item.parentId);
                              ref
                                  .read(selectedItemIdProvider.notifier)
                                  .select(item.id);
                            }
                          },
                        ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _InlineChipButton extends StatefulWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _InlineChipButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  State<_InlineChipButton> createState() => _InlineChipButtonState();
}

class _InlineChipButtonState extends State<_InlineChipButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6.5),
          decoration: BoxDecoration(
            color: _hover ? colors.surfaceHover : colors.calloutBg,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: _hover ? colors.borderStrong : colors.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(widget.icon, size: 15, color: colors.textSecondary),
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

class _DirectoryRow extends ConsumerStatefulWidget {
  final VaultItem item;
  final List<VaultItem> allItems;
  final VoidCallback onTap;

  const _DirectoryRow({
    required this.item,
    required this.allItems,
    required this.onTap,
  });

  @override
  ConsumerState<_DirectoryRow> createState() => _DirectoryRowState();
}

class _DirectoryRowState extends ConsumerState<_DirectoryRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    final storage = ref.watch(blobStorageProvider);
    final item = widget.item;
    final isFolder = item.type == ItemType.folder;
    final isNote = item.type == ItemType.note;
    final isImage = isImageMimeType(item.mimeType);
    final isLocalOnly = item.syncScope != SyncScope.both;

    File? thumbFile;
    if (isImage && item.blobHash != null) {
      try {
        thumbFile = storage.getBlobFile(item.blobHash!);
      } catch (_) {}
    }

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 1.5),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: _hover ? colors.surfaceHover : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              if (thumbFile != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: Image.file(
                    thumbFile,
                    width: 28,
                    height: 28,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Icon(
                      Icons.image_outlined,
                      size: 19,
                      color: colors.iconMuted,
                    ),
                  ),
                )
              else
                Container(
                  width: 28,
                  height: 28,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _hover ? colors.canvas : colors.calloutBg,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Icon(
                    isFolder
                        ? Icons.folder_outlined
                        : isNote
                            ? Icons.article_outlined
                            : isPdfMimeType(item.mimeType)
                                ? Icons.picture_as_pdf_outlined
                                : Icons.insert_drive_file_outlined,
                    size: 17,
                    color: colors.textSecondary,
                  ),
                ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayPageTitle(item.name, isNote: isNote),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NotionTheme.inter(
                        size: 14.5,
                        weight: FontWeight.w500,
                        color: colors.textPrimary,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      isFolder
                          ? 'Folder • ${formatUpdatedAt(item.updatedAt)}'
                          : isNote
                              ? 'Page • ${formatUpdatedAt(item.updatedAt)}'
                              : '${formatBytes(item.sizeBytes)} • ${formatUpdatedAt(item.updatedAt)}',
                      style: NotionTheme.inter(
                        size: 12,
                        color: colors.textTertiary,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
              if (isLocalOnly)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    'Local only',
                    style: NotionTheme.inter(
                      size: 11.5,
                      weight: FontWeight.w500,
                      color: colors.textTertiary,
                    ),
                  ),
                ),
              AnimatedOpacity(
                opacity: _hover ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 120),
                child: PopupMenuButton<_DirRowAction>(
                  tooltip: 'More options',
                  padding: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(
                      Icons.more_horiz_rounded,
                      size: 18,
                      color: colors.textSecondary,
                    ),
                  ),
                  onSelected: (action) async {
                    if (action == _DirRowAction.rename) {
                      final newName = await showNameInputDialog(
                        context,
                        title: 'Rename',
                        label: 'Name',
                        initialValue: displayPageTitle(item.name, isNote: isNote),
                        confirmLabel: 'Rename',
                      );
                      if (newName == null || newName == item.name) return;
                      await ref
                          .read(vaultServiceProvider)
                          .renameItem(item.id, newName);
                    } else if (action == _DirRowAction.move) {
                      final dest = await showMoveItemDialog(
                        context,
                        item: item,
                        allItems: widget.allItems,
                      );
                      if (dest == null || dest.folderId == item.parentId) return;
                      await ref
                          .read(vaultServiceProvider)
                          .moveItem(item.id, dest.folderId);
                    } else if (action == _DirRowAction.reEnableSync) {
                      await triggerReEnableSync(context, ref, item);
                    } else if (action == _DirRowAction.delete) {
                      await triggerThreeWayDelete(context, ref, item);
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: _DirRowAction.rename,
                      child: Text('Rename'),
                    ),
                    const PopupMenuItem(
                      value: _DirRowAction.move,
                      child: Text('Move to…'),
                    ),
                    if (isLocalOnly)
                      const PopupMenuItem(
                        value: _DirRowAction.reEnableSync,
                        child: Text('Re-enable sync'),
                      ),
                    const PopupMenuDivider(),
                    PopupMenuItem(
                      value: _DirRowAction.delete,
                      child: Text(
                        'Delete…',
                        style: TextStyle(color: colors.danger),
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
