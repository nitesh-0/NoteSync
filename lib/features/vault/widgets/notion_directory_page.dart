import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants.dart';
import '../../../core/storage/app_database.dart';
import '../../../core/utils/file_utils.dart';
import '../../delete_flow/delete_flow_ui.dart';
import '../theme/notion_theme.dart';
import '../vault_providers.dart';
import '../vault_service.dart';
import 'vault_dialogs.dart';

enum _DirRowAction { rename, move, reEnableSync, delete }

enum _CanvasAction { page, folder, image, file }

/// Pure, minimal Notion-style blank canvas for Home and every folder.
///
/// No toolbar buttons, no jargon, no empty-state clutter. Clicking or hovering
/// anywhere on the canvas reveals a clean 9-dots handle on the left with
/// smooth actions (Page, Folder, Image, File).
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
  late final VaultService _vaultService;

  /// Vertical offset (relative to the canvas stack) where the 9-dots handle
  /// appears after a click or hover.
  double? _activeY;
  bool _isPinned = false;
  bool _menuOpen = false;
  double _lastTapGlobalY = 0;

  final GlobalKey _canvasKey = GlobalKey();
  final GlobalKey _dotsKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _vaultService = ref.read(vaultServiceProvider);
    _syncFromWidget();
  }

  @override
  void didUpdateWidget(covariant NotionDirectoryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.folder?.id != widget.folder?.id) {
      unawaited(_flushTitle());
      _syncFromWidget();
      setState(() {
        _activeY = null;
        _isPinned = false;
      });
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
        ref
            .read(autoFocusTitleItemIdProvider.notifier)
            .clearIfMatches(folder.id);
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
    } catch (_) {}
  }

  double _toLocalY(double globalY) {
    final box = _canvasKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return 60;
    final local = box.globalToLocal(Offset(0, globalY)).dy;
    return local.clamp(12.0, (box.size.height - 44).clamp(12.0, 2000.0));
  }

  void _handleCanvasTap(TapUpDetails details) {
    _lastTapGlobalY = details.globalPosition.dy;
    final y = _toLocalY(details.globalPosition.dy);
    setState(() {
      _activeY = y - 14;
      _isPinned = true;
    });
  }

  void _handleCanvasHover(PointerEvent event) {
    if (_menuOpen || _isPinned) return;
    final y = _toLocalY(event.position.dy);
    if (_activeY == null || (y - 14 - _activeY!).abs() > 4) {
      setState(() => _activeY = y - 14);
    }
  }

  Future<void> _handleAction(_CanvasAction action) async {
    await _flushTitle();
    switch (action) {
      case _CanvasAction.page:
        final page = await ref
            .read(vaultServiceProvider)
            .createUntitledPage(parentId: widget.folder?.id);
        if (widget.folder != null) {
          ref.read(expandedFoldersProvider.notifier).expand(widget.folder!.id);
        }
        ref.read(autoFocusTitleItemIdProvider.notifier).request(page.id);
        ref.read(selectedFolderIdProvider.notifier).select(widget.folder?.id);
        ref.read(selectedItemIdProvider.notifier).select(page.id);
      case _CanvasAction.folder:
        final folder = await ref
            .read(vaultServiceProvider)
            .createUntitledFolder(parentId: widget.folder?.id);
        if (widget.folder != null) {
          ref.read(expandedFoldersProvider.notifier).expand(widget.folder!.id);
        }
        ref.read(autoFocusTitleItemIdProvider.notifier).request(folder.id);
        ref.read(selectedFolderIdProvider.notifier).select(folder.id);
        ref.read(selectedItemIdProvider.notifier).select(null);
      case _CanvasAction.image:
        await _importFile(imagesOnly: true);
      case _CanvasAction.file:
        await _importFile(imagesOnly: false);
    }
  }

  Future<void> _importFile({required bool imagesOnly}) async {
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
          SnackBar(content: Text('Could not import: $e')),
        );
      }
    }
  }

  Future<void> _openDotsMenu() async {
    final renderBox = _dotsKey.currentContext?.findRenderObject() as RenderBox?;
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (renderBox == null || overlay == null) return;

    final offset = renderBox.localToGlobal(Offset.zero, ancestor: overlay);
    final position = RelativeRect.fromLTRB(
      offset.dx,
      offset.dy + renderBox.size.height + 6,
      overlay.size.width - offset.dx - 220,
      overlay.size.height - offset.dy,
    );

    setState(() => _menuOpen = true);
    final colors = context.notion;
    final choice = await showMenu<_CanvasAction>(
      context: context,
      position: position,
      elevation: 8,
      color: colors.canvas,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: colors.borderStrong),
      ),
      items: const [
        PopupMenuItem(
          key: Key('dots_action_page'),
          value: _CanvasAction.page,
          height: 38,
          child: _CanvasMenuRow(icon: Icons.article_outlined, label: 'New page'),
        ),
        PopupMenuItem(
          key: Key('dots_action_folder'),
          value: _CanvasAction.folder,
          height: 38,
          child: _CanvasMenuRow(
            icon: Icons.create_new_folder_outlined,
            label: 'New folder',
          ),
        ),
        PopupMenuDivider(height: 8),
        PopupMenuItem(
          key: Key('dots_action_image'),
          value: _CanvasAction.image,
          height: 38,
          child: _CanvasMenuRow(
            icon: Icons.image_outlined,
            label: 'Add image',
          ),
        ),
        PopupMenuItem(
          key: Key('dots_action_file'),
          value: _CanvasAction.file,
          height: 38,
          child: _CanvasMenuRow(
            icon: Icons.attach_file_rounded,
            label: 'Add file',
          ),
        ),
      ],
    );
    if (mounted) {
      setState(() => _menuOpen = false);
    }
    if (choice != null) {
      await _handleAction(choice);
    }
    // Keep cursor coordinate referenced to avoid unused warning.
    assert(_lastTapGlobalY >= 0);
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
          final horizontalPadding = constraints.maxWidth > 900 ? 56.0 : 18.0;
          final minHeight = constraints.maxHeight;
          // Show 9-dots softly at title/first line until user hovers/clicks elsewhere.
          final handleY = _activeY ?? (folder == null ? 132.0 : 132.0);

          return MouseRegion(
            onHover: _handleCanvasHover,
            onExit: (_) {
              if (!_menuOpen && !_isPinned) {
                setState(() => _activeY = null);
              }
            },
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTapUp: _handleCanvasTap,
              child: SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: minHeight),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 760),
                      child: Stack(
                        key: _canvasKey,
                        children: [
                          // Main clean Notion column
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              horizontalPadding + 36,
                              64,
                              horizontalPadding,
                              120,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (folder == null)
                                  Text(
                                    'LocalVault',
                                    style: NotionTheme.inter(
                                      size: 40,
                                      weight: FontWeight.w700,
                                      height: 1.15,
                                      letterSpacing: -0.9,
                                      color: colors.textPrimary,
                                    ),
                                  )
                                else
                                  TextField(
                                    key: const Key('folder_title_field'),
                                    controller: _titleController,
                                    focusNode: _titleFocus,
                                    onChanged: _onTitleChanged,
                                    onSubmitted: (_) =>
                                        unawaited(_flushTitle()),
                                    style: NotionTheme.inter(
                                      size: 40,
                                      weight: FontWeight.w700,
                                      height: 1.15,
                                      letterSpacing: -0.9,
                                      color: colors.textPrimary,
                                    ),
                                    cursorColor: colors.accent,
                                    decoration: InputDecoration(
                                      hintText: 'Untitled',
                                      hintStyle: NotionTheme.inter(
                                        size: 40,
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
                                if (children.isNotEmpty) ...[
                                  const SizedBox(height: 28),
                                  for (final item in children)
                                    _DirectoryRow(
                                      item: item,
                                      allItems: widget.allItems,
                                      onTap: () async {
                                        await _flushTitle();
                                        if (item.type == ItemType.folder) {
                                          ref
                                              .read(
                                                expandedFoldersProvider.notifier,
                                              )
                                              .expand(item.id);
                                          ref
                                              .read(
                                                selectedFolderIdProvider
                                                    .notifier,
                                              )
                                              .select(item.id);
                                          ref
                                              .read(
                                                selectedItemIdProvider.notifier,
                                              )
                                              .select(null);
                                        } else {
                                          ref
                                              .read(
                                                selectedFolderIdProvider
                                                    .notifier,
                                              )
                                              .select(item.parentId);
                                          ref
                                              .read(
                                                selectedItemIdProvider.notifier,
                                              )
                                              .select(item.id);
                                        }
                                      },
                                    ),
                                ],
                                // Clean blank writing space — click anywhere to place 9-dots handle
                                const SizedBox(height: 360),
                              ],
                            ),
                          ),

                          // Floating 9-dots handle on the left of wherever user clicks/hovers
                          AnimatedPositioned(
                            duration: const Duration(milliseconds: 90),
                            curve: Curves.easeOutCubic,
                            left: horizontalPadding - 2,
                            top: handleY,
                            child: AnimatedOpacity(
                              opacity: (_activeY != null || _menuOpen || _isPinned)
                                  ? 1.0
                                  : 0.32,
                              duration: const Duration(milliseconds: 140),
                              child: _NineDotsHandle(
                                key: _dotsKey,
                                isActive: _menuOpen,
                                onTap: _openDotsMenu,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _NineDotsHandle extends StatefulWidget {
  final bool isActive;
  final VoidCallback onTap;

  const _NineDotsHandle({
    super.key,
    required this.isActive,
    required this.onTap,
  });

  @override
  State<_NineDotsHandle> createState() => _NineDotsHandleState();
}

class _NineDotsHandleState extends State<_NineDotsHandle> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    final highlighted = _hover || widget.isActive;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Tooltip(
        message: 'Add',
        waitDuration: const Duration(milliseconds: 400),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: highlighted ? colors.surfaceHover : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Icon(
              Icons.apps_rounded,
              size: 18,
              color: highlighted ? colors.textPrimary : colors.textTertiary,
            ),
          ),
        ),
      ),
    );
  }
}

class _CanvasMenuRow extends StatelessWidget {
  final IconData icon;
  final String label;

  const _CanvasMenuRow({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: Row(
        children: [
          Icon(icon, size: 17, color: colors.textSecondary),
          const SizedBox(width: 11),
          Text(
            label,
            style: NotionTheme.inter(
              size: 13.5,
              weight: FontWeight.w500,
              color: colors.textPrimary,
              height: 1.2,
            ),
          ),
        ],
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
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 1.5),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          decoration: BoxDecoration(
            color: _hover ? colors.surfaceHover : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            children: [
              if (thumbFile != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: Image.file(
                    thumbFile,
                    width: 24,
                    height: 24,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Icon(
                      Icons.image_outlined,
                      size: 18,
                      color: colors.iconMuted,
                    ),
                  ),
                )
              else
                Icon(
                  isFolder
                      ? Icons.folder_outlined
                      : isNote
                          ? Icons.article_outlined
                          : isPdfMimeType(item.mimeType)
                              ? Icons.picture_as_pdf_outlined
                              : Icons.insert_drive_file_outlined,
                  size: 18,
                  color: colors.iconMuted,
                ),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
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
              ),
              if (isLocalOnly)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    'Local',
                    style: NotionTheme.inter(
                      size: 11.5,
                      color: colors.textTertiary,
                    ),
                  ),
                ),
              AnimatedOpacity(
                opacity: _hover ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 110),
                child: PopupMenuButton<_DirRowAction>(
                  tooltip: 'More options',
                  padding: EdgeInsets.zero,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(
                        Icons.more_horiz_rounded,
                        size: 17,
                        color: colors.textSecondary,
                      ),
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
