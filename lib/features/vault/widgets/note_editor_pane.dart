import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants.dart';
import '../../../core/storage/app_database.dart';
import '../../../core/utils/file_utils.dart';
import '../../delete_flow/delete_flow_ui.dart';
import '../../sync/sync_providers.dart';
import '../models/page_document.dart';
import '../theme/notion_theme.dart';
import '../vault_providers.dart';
import '../vault_service.dart';
import 'vault_dialogs.dart';

enum _InsertChoice {
  text,
  heading1,
  heading2,
  heading3,
  bullet,
  todo,
  callout,
  divider,
  image,
  file,
  subpage,
}

/// Notion-style distraction-free free-text page editor.
///
/// No Edit/Preview mode switch: write freely anywhere on the page, edit the
/// title directly at the top, turn lines into headings/checklists/callouts,
/// and import images or files directly in-place inside the page.
class NoteEditorPane extends ConsumerStatefulWidget {
  final VaultItem item;
  final Duration autosaveDelay;

  const NoteEditorPane({
    super.key,
    required this.item,
    this.autosaveDelay = const Duration(milliseconds: 800),
  });

  @override
  ConsumerState<NoteEditorPane> createState() => NoteEditorPaneState();
}

class NoteEditorPaneState extends ConsumerState<NoteEditorPane> {
  final TextEditingController _titleController = TextEditingController();
  final FocusNode _titleFocus = FocusNode();

  final Map<String, TextEditingController> _controllers = {};
  final Map<String, FocusNode> _focusNodes = {};
  final Map<String, LayerLink> _layerLinks = {};
  OverlayEntry? _toolbarOverlay;
  List<PageBlock> _blocks = [];
  late final VaultService _vaultService;

  Timer? _saveTimer;
  Timer? _titleTimer;

  bool _isLoading = true;
  String? _loadError;
  String? _activeItemId;
  String? _lastSavedSerialized;
  String? _lastSavedBlobHash;
  String? _lastSavedTitle;
  String? _hoveredBlockId;
  String? _focusedBlockId;
  String? _selectedRangeBlockId;
  String? _slashMenuBlockId;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _vaultService = ref.read(vaultServiceProvider);
    _loadItem(widget.item);
  }

  @override
  void didUpdateWidget(covariant NoteEditorPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id) {
      unawaited(flushPendingSave());
      _loadItem(widget.item);
    } else {
      if (oldWidget.item.name != widget.item.name &&
          widget.item.name != _lastSavedTitle &&
          !_titleFocus.hasFocus) {
        _lastSavedTitle = widget.item.name;
        _titleController.text = displayPageTitle(widget.item.name, isNote: true);
      }
      if (oldWidget.item.blobHash != widget.item.blobHash &&
          widget.item.blobHash != _lastSavedBlobHash &&
          !_isLoading &&
          ref.read(pageSaveStateProvider) != PageSaveState.unsaved &&
          ref.read(pageSaveStateProvider) != PageSaveState.saving) {
        _loadItem(widget.item);
      }
    }
  }

  @override
  void dispose() {
    _removeToolbarOverlay();
    _saveTimer?.cancel();
    _titleTimer?.cancel();
    if (!_isLoading && _loadError == null && _activeItemId != null) {
      final itemId = _activeItemId!;
      final serialized = PageDocument.serialize(_blocks);
      final title = _titleController.text.trim();
      if (serialized != _lastSavedSerialized) {
        unawaited(_vaultService.saveNoteContent(itemId: itemId, content: serialized));
      }
      if (title.isNotEmpty && title != _lastSavedTitle) {
        unawaited(_vaultService.renameItem(itemId, title));
      }
    }
    _disposeBlockControllers();
    _titleController.dispose();
    _titleFocus.dispose();
    super.dispose();
  }

  void _disposeBlockControllers() {
    _removeToolbarOverlay();
    for (final c in _controllers.values) {
      c.dispose();
    }
    for (final f in _focusNodes.values) {
      f.dispose();
    }
    _controllers.clear();
    _focusNodes.clear();
    _layerLinks.clear();
  }

  LayerLink _layerLinkFor(String blockId) {
    return _layerLinks.putIfAbsent(blockId, LayerLink.new);
  }

  void _removeToolbarOverlay() {
    _toolbarOverlay?.remove();
    _toolbarOverlay = null;
  }

  void _syncToolbarOverlay() {
    final blockId = _selectedRangeBlockId;
    if (!mounted || blockId == null) {
      _removeToolbarOverlay();
      return;
    }

    final index = _blocks.indexWhere((b) => b.id == blockId);
    if (index == -1) {
      _removeToolbarOverlay();
      return;
    }

    final block = _blocks[index];
    if (block.type == PageBlockType.divider ||
        block.type == PageBlockType.image ||
        block.type == PageBlockType.file) {
      _removeToolbarOverlay();
      return;
    }

    final link = _layerLinkFor(blockId);
    final overlay = Overlay.maybeOf(context);
    if (overlay == null) return;

    if (_toolbarOverlay != null) {
      _toolbarOverlay!.markNeedsBuild();
      return;
    }

    _toolbarOverlay = OverlayEntry(
      builder: (overlayContext) {
        final activeBlockId = _selectedRangeBlockId;
        if (activeBlockId == null || !mounted) {
          return const SizedBox.shrink();
        }
        final activeIdx = _blocks.indexWhere((b) => b.id == activeBlockId);
        if (activeIdx == -1) return const SizedBox.shrink();
        final activeBlock = _blocks[activeIdx];
        final activeLink = _layerLinkFor(activeBlockId);

        return Positioned(
          child: CompositedTransformFollower(
            link: activeLink,
            showWhenUnlinked: false,
            targetAnchor: Alignment.topLeft,
            followerAnchor: Alignment.bottomLeft,
            offset: const Offset(0, -6),
            child: Align(
              alignment: Alignment.bottomLeft,
              child: TextFieldTapRegion(
                child: Material(
                  type: MaterialType.transparency,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: _SelectionFormatToolbar(
                      activeType: activeBlock.type,
                      onTurnInto: (newType) {
                        final currentText = _controllers[activeBlock.id]?.text ??
                            activeBlock.text;
                        _convertBlock(activeIdx, newType, currentText);
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
    // Keep parameter referenced cleanly.
    assert(link == _layerLinkFor(blockId));
    overlay.insert(_toolbarOverlay!);
  }

  TextEditingController _controllerFor(PageBlock block) {
    return _controllers.putIfAbsent(block.id, () {
      final ctrl = TextEditingController(text: block.text);
      ctrl.addListener(() => _onSelectionChanged(block.id, ctrl));
      return ctrl;
    });
  }

  FocusNode _focusFor(PageBlock block) {
    return _focusNodes.putIfAbsent(block.id, () {
      final fn = FocusNode();
      fn.addListener(() {
        if (!mounted) return;
        if (fn.hasFocus) {
          if (_focusedBlockId != block.id) {
            setState(() => _focusedBlockId = block.id);
          }
        } else {
          if (_selectedRangeBlockId == block.id) {
            _selectedRangeBlockId = null;
            _removeToolbarOverlay();
          }
        }
      });
      return fn;
    });
  }

  void _onSelectionChanged(String blockId, TextEditingController ctrl) {
    if (!mounted) return;
    final hasRange = ctrl.selection.isValid && !ctrl.selection.isCollapsed;
    if (hasRange) {
      final changed = _selectedRangeBlockId != blockId;
      _selectedRangeBlockId = blockId;
      if (changed || _toolbarOverlay == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _syncToolbarOverlay();
        });
      }
    } else if (_selectedRangeBlockId == blockId) {
      _selectedRangeBlockId = null;
      _removeToolbarOverlay();
    }
  }

  Future<void> _loadItem(VaultItem item) async {
    final gen = ++_loadGeneration;
    _saveTimer?.cancel();
    _titleTimer?.cancel();
    setState(() {
      _activeItemId = item.id;
      _isLoading = true;
      _loadError = null;
      _slashMenuBlockId = null;
      _lastSavedTitle = item.name;
      _titleController.text = displayPageTitle(item.name, isNote: true);
    });
    _setSaveState(PageSaveState.saved);

    try {
      final allItemsNow = await ref.read(vaultDaoProvider).getAllItems();
      final text = await ref.read(vaultServiceProvider).loadNoteContent(item);
      if (!mounted || gen != _loadGeneration) return;

      _disposeBlockControllers();
      final hasChildren = allItemsNow.any((e) => e.parentId == item.id);
      final parsed = (text.isEmpty && hasChildren)
          ? <PageBlock>[]
          : PageDocument.parse(text);

      // Ensure any child image attached to this page (e.g. from an earlier
      // import) lives inside `_blocks` so clicking below it always inserts a
      // new line directly BELOW the image — never above it.
      final embeddedIds = {
        for (final b in parsed)
          if (b.refItemId != null && b.refItemId!.isNotEmpty) b.refItemId!,
      };
      for (final child in allItemsNow) {
        if (child.parentId == item.id &&
            child.type == ItemType.file &&
            isImageMimeType(child.mimeType) &&
            !embeddedIds.contains(child.id)) {
          parsed.add(
            PageBlock.create(
              PageBlockType.image,
              refItemId: child.id,
              refName: child.name,
            ),
          );
          embeddedIds.add(child.id);
        }
      }

      for (final block in parsed) {
        _controllerFor(block);
        _focusFor(block);
      }

      setState(() {
        _blocks = parsed;
        _lastSavedSerialized = text;
        _lastSavedBlobHash = item.blobHash;
        _isLoading = false;
      });

      if (ref.read(autoFocusTitleItemIdProvider) == item.id) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _activeItemId != item.id) return;
          ref.read(autoFocusTitleItemIdProvider.notifier).clearIfMatches(item.id);
          _titleFocus.requestFocus();
          _titleController.selection = TextSelection(
            baseOffset: 0,
            extentOffset: _titleController.text.length,
          );
        });
      }
    } catch (e) {
      if (!mounted || gen != _loadGeneration) return;
      setState(() {
        _isLoading = false;
        _loadError = 'Unable to open this page: $e';
      });
    }
  }

  void _setSaveState(PageSaveState next) {
    if (!mounted) return;
    Future.microtask(() {
      if (mounted) {
        ref.read(pageSaveStateProvider.notifier).set(next);
      }
    });
  }

  void _scheduleContentSave() {
    if (_isLoading || _loadError != null) return;
    final current = PageDocument.serialize(_blocks);
    if (current == _lastSavedSerialized) {
      _saveTimer?.cancel();
      _setSaveState(PageSaveState.saved);
      return;
    }
    _setSaveState(PageSaveState.unsaved);
    _saveTimer?.cancel();
    _saveTimer = Timer(widget.autosaveDelay, () {
      unawaited(flushPendingSave());
    });
  }

  void _onTitleChanged(String value) {
    _titleTimer?.cancel();
    _setSaveState(PageSaveState.unsaved);
    _titleTimer = Timer(const Duration(milliseconds: 500), () {
      unawaited(_flushTitleSave());
    });
  }

  Future<void> _flushTitleSave() async {
    _titleTimer?.cancel();
    final itemId = _activeItemId;
    if (itemId == null) return;
    final raw = _titleController.text.trim();
    if (raw.isEmpty || raw == _lastSavedTitle) return;
    final service = ref.read(vaultServiceProvider);
    try {
      final updated = await service.renameItem(itemId, raw);
      if (!mounted || _activeItemId != itemId) return;
      _lastSavedTitle = updated.name;
      _setSaveState(PageSaveState.saved);
    } catch (_) {
      _setSaveState(PageSaveState.error);
    }
  }

  /// Flushes pending title and content edits immediately.
  Future<void> flushPendingSave() async {
    _saveTimer?.cancel();
    await _flushTitleSave();

    final itemId = _activeItemId;
    if (itemId == null || _isLoading || _loadError != null) return;
    final serialized = PageDocument.serialize(_blocks);
    if (serialized == _lastSavedSerialized) return;

    final service = ref.read(vaultServiceProvider);
    _setSaveState(PageSaveState.saving);

    try {
      final updated =
          await service.saveNoteContent(itemId: itemId, content: serialized);
      if (!mounted || _activeItemId != itemId) return;
      final stillLatest = PageDocument.serialize(_blocks) == serialized;
      _lastSavedSerialized = serialized;
      _lastSavedBlobHash = updated.blobHash;
      _setSaveState(stillLatest ? PageSaveState.saved : PageSaveState.unsaved);
      ref.read(syncSchedulerProvider).scheduleDebouncedSync();
    } catch (_) {
      if (!mounted || _activeItemId != itemId) return;
      _setSaveState(PageSaveState.error);
    }
  }

  void _onBlockTextChanged(int index, String value) {
    final block = _blocks[index];

    // Slash menu trigger when typing '/' on an empty plain text block.
    if (block.type == PageBlockType.text && value == '/') {
      setState(() => _slashMenuBlockId = block.id);
    } else if (_slashMenuBlockId == block.id && value != '/') {
      setState(() => _slashMenuBlockId = null);
    }

    // Smooth Notion-like auto-formatting shortcuts (no mode switch!).
    if (block.type == PageBlockType.text) {
      if (value.startsWith('### ')) {
        _convertBlock(index, PageBlockType.heading3, value.substring(4));
        return;
      }
      if (value.startsWith('## ')) {
        _convertBlock(index, PageBlockType.heading2, value.substring(3));
        return;
      }
      if (value.startsWith('# ')) {
        _convertBlock(index, PageBlockType.heading1, value.substring(2));
        return;
      }
      if (value.startsWith('- [ ] ') || value.startsWith('[] ')) {
        final stripped =
            value.startsWith('- [ ] ') ? value.substring(6) : value.substring(3);
        _convertBlock(index, PageBlockType.todo, stripped);
        return;
      }
      if (value.startsWith('- ')) {
        _convertBlock(index, PageBlockType.bullet, value.substring(2));
        return;
      }
      if (value.startsWith('> ')) {
        _convertBlock(index, PageBlockType.callout, value.substring(2));
        return;
      }
      if (value == '---') {
        setState(() {
          _blocks[index] = block.copyWith(type: PageBlockType.divider, text: '');
          final next = PageBlock.create(PageBlockType.text);
          _blocks.insert(index + 1, next);
          _controllerFor(next);
          _focusFor(next).requestFocus();
        });
        _scheduleContentSave();
        return;
      }
    }

    _blocks[index] = block.copyWith(text: value);
    _scheduleContentSave();
  }

  void _convertBlock(int index, PageBlockType type, String newText) {
    final block = _blocks[index];
    final controller = _controllerFor(block);
    controller.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: newText.length),
    );
    setState(() {
      _blocks[index] = block.copyWith(type: type, text: newText);
      _slashMenuBlockId = null;
    });
    _toolbarOverlay?.markNeedsBuild();
    _focusFor(block).requestFocus();
    _scheduleContentSave();
  }

  void _insertBlockAfter(int index, PageBlock newBlock, {bool focus = true}) {
    setState(() {
      _blocks.insert(index + 1, newBlock);
      _slashMenuBlockId = null;
    });
    if (focus && newBlock.type != PageBlockType.divider &&
        newBlock.type != PageBlockType.image &&
        newBlock.type != PageBlockType.file) {
      _controllerFor(newBlock);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusFor(newBlock).requestFocus();
      });
    }
    _scheduleContentSave();
  }

  void _removeBlockAt(int index) {
    final removed = _blocks[index];
    final hadPrev = index > 0;
    setState(() {
      _blocks.removeAt(index);
      _slashMenuBlockId = null;
      if (_focusedBlockId == removed.id) _focusedBlockId = null;
    });
    _controllers.remove(removed.id)?.dispose();
    _focusNodes.remove(removed.id)?.dispose();
    _layerLinks.remove(removed.id);
    if (_selectedRangeBlockId == removed.id) {
      _selectedRangeBlockId = null;
      _removeToolbarOverlay();
    }

    if (hadPrev && _blocks.isNotEmpty) {
      final prevIndex = (index - 1).clamp(0, _blocks.length - 1);
      final prev = _blocks[prevIndex];
      if (prev.type != PageBlockType.divider &&
          prev.type != PageBlockType.image &&
          prev.type != PageBlockType.file) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _focusFor(prev).requestFocus();
        });
      }
    } else {
      // Deleted the very first/only line — simply release focus cleanly
      // without jumping up to the title or leaving a stuck blank line.
      FocusManager.instance.primaryFocus?.unfocus();
    }
    _scheduleContentSave();
  }

  void _moveBlock(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _blocks.length) return;
    setState(() {
      final item = _blocks.removeAt(index);
      _blocks.insert(target, item);
    });
    _scheduleContentSave();
  }

  Future<void> _handleInsertChoice(int afterIndex, _InsertChoice choice,
      {bool replaceEmpty = false}) async {
    if (choice == _InsertChoice.image || choice == _InsertChoice.file) {
      await _importEmbeddedMedia(
        afterIndex: afterIndex,
        imagesOnly: choice == _InsertChoice.image,
        replaceEmpty: replaceEmpty,
      );
      return;
    }

    if (choice == _InsertChoice.subpage) {
      await flushPendingSave();
      // Sub-page nested directly inside THIS page (Notion page-only hierarchy!).
      final page = await ref
          .read(vaultServiceProvider)
          .createUntitledPage(parentId: widget.item.id);
      ref.read(expandedFoldersProvider.notifier).expand(widget.item.id);
      ref.read(autoFocusTitleItemIdProvider.notifier).request(page.id);
      ref.read(selectedFolderIdProvider.notifier).select(null);
      ref.read(selectedItemIdProvider.notifier).select(page.id);
      return;
    }

    final type = switch (choice) {
      _InsertChoice.text => PageBlockType.text,
      _InsertChoice.heading1 => PageBlockType.heading1,
      _InsertChoice.heading2 => PageBlockType.heading2,
      _InsertChoice.heading3 => PageBlockType.heading3,
      _InsertChoice.bullet => PageBlockType.bullet,
      _InsertChoice.todo => PageBlockType.todo,
      _InsertChoice.callout => PageBlockType.callout,
      _InsertChoice.divider => PageBlockType.divider,
      _ => PageBlockType.text,
    };

    if (replaceEmpty && afterIndex >= 0 && afterIndex < _blocks.length) {
      if (type == PageBlockType.divider) {
        setState(() {
          _blocks[afterIndex] =
              _blocks[afterIndex].copyWith(type: PageBlockType.divider, text: '');
          _slashMenuBlockId = null;
        });
        _insertBlockAfter(afterIndex, PageBlock.create(PageBlockType.text));
      } else {
        _convertBlock(afterIndex, type, '');
      }
      return;
    }

    _insertBlockAfter(afterIndex, PageBlock.create(type));
  }

  Future<void> _importEmbeddedMedia({
    required int afterIndex,
    required bool imagesOnly,
    bool replaceEmpty = false,
  }) async {
    try {
      final importer = ref.read(fileImportServiceProvider);
      final imported = imagesOnly
          ? await importer.pickAndImportImage(parentId: widget.item.id)
          : await importer.pickAndImportFile(parentId: widget.item.id);
      if (imported == null || !mounted) return;

      final isImg = isImageMimeType(imported.mimeType);
      final mediaBlock = PageBlock.create(
        isImg ? PageBlockType.image : PageBlockType.file,
        refItemId: imported.id,
        refName: imported.name,
      );

      setState(() {
        _slashMenuBlockId = null;
        final insertIdx =
            (afterIndex >= 0 && afterIndex < _blocks.length)
                ? afterIndex
                : _blocks.length - 1;
        if (replaceEmpty &&
            _blocks[insertIdx].type == PageBlockType.text &&
            (_blocks[insertIdx].text.isEmpty || _blocks[insertIdx].text == '/')) {
          _blocks[insertIdx] = mediaBlock;
          _blocks.insert(insertIdx + 1, PageBlock.create(PageBlockType.text));
        } else {
          _blocks.insert(insertIdx + 1, mediaBlock);
          _blocks.insert(insertIdx + 2, PageBlock.create(PageBlockType.text));
        }
      });
      await flushPendingSave();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not import file: $e')),
        );
      }
    }
  }

  void _focusLastEditableOrAppend() {
    if (_blocks.isEmpty) {
      final fresh = PageBlock.create(PageBlockType.text);
      setState(() => _blocks.add(fresh));
      _controllerFor(fresh);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusFor(fresh).requestFocus();
      });
      return;
    }

    final last = _blocks.last;
    final lastText = _controllers[last.id]?.text ?? last.text;
    // If the last block is already an empty plain text line, just focus it.
    if (last.type == PageBlockType.text && lastText.isEmpty) {
      _focusFor(last).requestFocus();
      return;
    }

    // Otherwise create a brand new blank line right below it (including below
    // any image, file, divider, or written line!) and focus it.
    _insertBlockAfter(_blocks.length - 1, PageBlock.create(PageBlockType.text));
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    final allItems = ref.watch(allItemsProvider).value ?? const <VaultItem>[];
    final itemsById = {for (final i in allItems) i.id: i};
    final embeddedIds = {
      for (final b in _blocks)
        if (b.refItemId != null && b.refItemId!.isNotEmpty) b.refItemId!,
    };
    // Only show direct immediate children of THIS page (never grandchildren,
    // and never duplicate files already embedded inline on a line).
    final directChildren = allItems
        .where((e) => e.parentId == widget.item.id && !embeddedIds.contains(e.id))
        .toList();

    if (_isLoading) {
      return ColoredBox(
        color: colors.canvas,
        child: const Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    if (_loadError != null) {
      return ColoredBox(
        color: colors.canvas,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Text(
              _loadError!,
              style: NotionTheme.inter(size: 14, color: colors.danger),
            ),
          ),
        ),
      );
    }

    return ColoredBox(
      color: colors.canvas,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final horizontalPadding = constraints.maxWidth > 900 ? 64.0 : 20.0;
          return GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: _focusLastEditableOrAppend,
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                horizontalPadding,
                52,
                horizontalPadding,
                160,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Big Notion page title — edits live, zero modal popups!
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          SizedBox(
                            width: 38,
                            child: _blocks.isEmpty
                                ? PopupMenuButton<_InsertChoice>(
                                    key: const Key('page_dots_menu'),
                                    tooltip: 'Add',
                                    padding: EdgeInsets.zero,
                                    constraints:
                                        const BoxConstraints(minWidth: 215),
                                    child: MouseRegion(
                                      cursor: SystemMouseCursors.click,
                                      child: Padding(
                                        padding: const EdgeInsets.all(4),
                                        child: Icon(
                                          Icons.apps_rounded,
                                          size: 17,
                                          color: colors.textTertiary,
                                        ),
                                      ),
                                    ),
                                    onSelected: (choice) =>
                                        _handleInsertChoice(-1, choice),
                                    itemBuilder: (_) =>
                                        _buildInsertMenuItems(colors),
                                  )
                                : const SizedBox.shrink(),
                          ),
                          Expanded(
                            child: TextField(
                              key: const Key('page_title_field'),
                              controller: _titleController,
                              focusNode: _titleFocus,
                              onChanged: _onTitleChanged,
                              onSubmitted: (_) => _focusFirstBlock(),
                              maxLines: null,
                              style: NotionTheme.inter(
                                size: 38,
                                weight: FontWeight.w700,
                                height: 1.18,
                                letterSpacing: -0.85,
                                color: colors.textPrimary,
                              ),
                              cursorColor: colors.accent,
                              decoration: InputDecoration(
                                hintText: 'Untitled',
                                hintStyle: NotionTheme.inter(
                                  size: 38,
                                  weight: FontWeight.w700,
                                  height: 1.18,
                                  letterSpacing: -0.85,
                                  color: colors.textTertiary,
                                ),
                                border: InputBorder.none,
                                isCollapsed: true,
                                contentPadding: EdgeInsets.zero,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),

                      // Free-form Notion block canvas (clean blank page, 9-dots handle on left)
                      for (var i = 0; i < _blocks.length; i++) ...[
                        _buildBlockRow(i, _blocks[i], itemsById),
                        if (_slashMenuBlockId == _blocks[i].id)
                          _SlashCommandMenu(
                            onSelect: (choice) => _handleInsertChoice(
                              i,
                              choice,
                              replaceEmpty: true,
                            ),
                            onDismiss: () =>
                                setState(() => _slashMenuBlockId = null),
                          ),
                      ],

                      // Direct immediate sub-pages created inside THIS page only
                      if (directChildren.isNotEmpty) ...[
                        const SizedBox(height: 20),
                        // Direct immediate sub-pages/files (images are already
                        // inside `_blocks` so clicking below an image always
                        // inserts a new line right below it).
                        for (final child in directChildren)
                          if (!(child.type == ItemType.file &&
                              isImageMimeType(child.mimeType)))
                            _NestedChildPageRow(
                              item: child,
                              allItems: allItems,
                              onTap: () async {
                                await flushPendingSave();
                                ref
                                    .read(selectedFolderIdProvider.notifier)
                                    .select(
                                      child.type == 'folder' ? child.id : null,
                                    );
                                ref
                                    .read(selectedItemIdProvider.notifier)
                                    .select(
                                      child.type == 'folder' ? null : child.id,
                                    );
                              },
                            ),
                      ],

                      // Clickable writing runway below the last block
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: _focusLastEditableOrAppend,
                        child: const SizedBox(height: 220),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _focusFirstBlock() {
    unawaited(_flushTitleSave());
    if (_blocks.isEmpty) {
      _insertBlockAfter(-1, PageBlock.create(PageBlockType.text));
      return;
    }
    final first = _blocks.first;
    if (first.type != PageBlockType.divider &&
        first.type != PageBlockType.image &&
        first.type != PageBlockType.file) {
      _focusFor(first).requestFocus();
    }
  }

  Widget _buildBlockRow(
    int index,
    PageBlock block,
    Map<String, VaultItem> itemsById,
  ) {
    final colors = context.notion;
    final isHovered = _hoveredBlockId == block.id;

    Widget content;
    switch (block.type) {
      case PageBlockType.divider:
        content = Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Divider(color: colors.borderStrong, height: 1),
        );
      case PageBlockType.image:
        content = _EmbeddedImageBlock(
          block: block,
          referencedItem:
              block.refItemId != null ? itemsById[block.refItemId!] : null,
          onOpenNested: (fileItem) async {
            await flushPendingSave();
            ref.read(selectedFolderIdProvider.notifier).select(null);
            ref.read(selectedItemIdProvider.notifier).select(fileItem.id);
          },
          onRemove: () => _removeBlockAt(index),
        );
      case PageBlockType.file:
        content = _EmbeddedFileBlock(
          block: block,
          referencedItem:
              block.refItemId != null ? itemsById[block.refItemId!] : null,
          onOpenNested: (fileItem) async {
            await flushPendingSave();
            ref.read(selectedFolderIdProvider.notifier).select(null);
            ref.read(selectedItemIdProvider.notifier).select(fileItem.id);
          },
          onRemove: () => _removeBlockAt(index),
        );
      case PageBlockType.todo:
        content = _buildEditableBlock(
          index: index,
          block: block,
          style: NotionTheme.inter(
            size: 15.5,
            weight: FontWeight.w400,
            height: 1.6,
            color: block.checked ? colors.textTertiary : colors.textPrimary,
            decoration: block.checked ? TextDecoration.lineThrough : null,
          ),
          hint: 'To-do',
          leading: Padding(
            padding: const EdgeInsets.only(right: 10, top: 3),
            child: InkWell(
              borderRadius: BorderRadius.circular(4),
              onTap: () {
                setState(() {
                  _blocks[index] = block.copyWith(checked: !block.checked);
                });
                _scheduleContentSave();
              },
              child: Container(
                width: 17,
                height: 17,
                decoration: BoxDecoration(
                  color: block.checked ? colors.accent : Colors.transparent,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: block.checked ? colors.accent : colors.textSecondary,
                    width: 1.4,
                  ),
                ),
                child: block.checked
                    ? const Icon(Icons.check_rounded,
                        size: 13, color: Colors.white)
                    : null,
              ),
            ),
          ),
        );
      case PageBlockType.bullet:
        content = _buildEditableBlock(
          index: index,
          block: block,
          style: NotionTheme.inter(
            size: 15.5,
            height: 1.65,
            color: colors.textPrimary,
          ),
          hint: 'List item',
          leading: Padding(
            padding: const EdgeInsets.only(left: 6, right: 11, top: 10),
            child: Container(
              width: 5.5,
              height: 5.5,
              decoration: BoxDecoration(
                color: colors.textPrimary,
                shape: BoxShape.circle,
              ),
            ),
          ),
        );
      case PageBlockType.heading1:
        content = Padding(
          padding: const EdgeInsets.only(top: 18, bottom: 4),
          child: _buildEditableBlock(
            index: index,
            block: block,
            style: NotionTheme.inter(
              size: 26,
              weight: FontWeight.w700,
              height: 1.28,
              letterSpacing: -0.45,
              color: colors.textPrimary,
            ),
            hint: 'Heading 1',
          ),
        );
      case PageBlockType.heading2:
        content = Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 3),
          child: _buildEditableBlock(
            index: index,
            block: block,
            style: NotionTheme.inter(
              size: 20,
              weight: FontWeight.w600,
              height: 1.35,
              letterSpacing: -0.25,
              color: colors.textPrimary,
            ),
            hint: 'Heading 2',
          ),
        );
      case PageBlockType.heading3:
        content = Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 2),
          child: _buildEditableBlock(
            index: index,
            block: block,
            style: NotionTheme.inter(
              size: 17,
              weight: FontWeight.w600,
              height: 1.4,
              letterSpacing: -0.1,
              color: colors.textPrimary,
            ),
            hint: 'Heading 3',
          ),
        );
      case PageBlockType.callout:
        content = Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: colors.calloutBg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: colors.border),
          ),
          child: _buildEditableBlock(
            index: index,
            block: block,
            style: NotionTheme.inter(
              size: 15,
              height: 1.6,
              color: colors.textPrimary,
            ),
            hint: 'Callout note…',
            leading: Padding(
              padding: const EdgeInsets.only(right: 10, top: 2),
              child: Icon(
                Icons.lightbulb_outline_rounded,
                size: 18,
                color: colors.textSecondary,
              ),
            ),
          ),
        );
      case PageBlockType.text:
        content = _buildEditableBlock(
          index: index,
          block: block,
          style: NotionTheme.inter(
            size: 15.5,
            height: 1.68,
            color: colors.textPrimary,
          ),
          hint: index == 0 ? "Write anything, or type '/' …" : '',
        );
    }

    final isEmptyFocusedText = block.type == PageBlockType.text &&
        (_controllers[block.id]?.text ?? block.text).isEmpty &&
        _focusedBlockId == block.id;
    // Hide the 9-dots handle while actively writing text; show it cleanly on
    // hover or on a focused empty line.
    final showDots = isHovered || isEmptyFocusedText;

    return MouseRegion(
      onEnter: (_) => setState(() => _hoveredBlockId = block.id),
      onExit: (_) {
        if (_hoveredBlockId == block.id) {
          setState(() => _hoveredBlockId = null);
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Clean 9-dots handle (hidden while writing, appears on hover or empty line)
            SizedBox(
              width: 38,
              child: Padding(
                padding: const EdgeInsets.only(top: 3),
                child: AnimatedOpacity(
                  opacity: showDots ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 110),
                  child: PopupMenuButton<_InsertChoice>(
                    key: index == 0 ? const Key('page_dots_menu') : null,
                    tooltip: 'Turn into / Insert',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 215),
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          Icons.apps_rounded,
                          size: 17,
                          color: (isHovered || _focusedBlockId == block.id)
                              ? colors.textPrimary
                              : colors.textTertiary,
                        ),
                      ),
                    ),
                    onSelected: (choice) => _handleInsertChoice(
                      index,
                      choice,
                      replaceEmpty: (choice == _InsertChoice.image ||
                              choice == _InsertChoice.file) ||
                          (_blocks[index].type == PageBlockType.text &&
                              _blocks[index].text.isEmpty),
                    ),
                    itemBuilder: (_) => [
                      ..._buildInsertMenuItems(colors),
                      if (_blocks.length > 1) ...[
                        const PopupMenuDivider(),
                        PopupMenuItem<_InsertChoice>(
                          enabled: false,
                          height: 34,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _MiniIconBtn(
                                tooltip: 'Move up',
                                icon: Icons.arrow_upward_rounded,
                                onTap: () {
                                  Navigator.of(context).pop();
                                  _moveBlock(index, -1);
                                },
                              ),
                              _MiniIconBtn(
                                tooltip: 'Move down',
                                icon: Icons.arrow_downward_rounded,
                                onTap: () {
                                  Navigator.of(context).pop();
                                  _moveBlock(index, 1);
                                },
                              ),
                              _MiniIconBtn(
                                tooltip: 'Delete block',
                                icon: Icons.delete_outline_rounded,
                                color: colors.danger,
                                onTap: () {
                                  Navigator.of(context).pop();
                                  _removeBlockAt(index);
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: CompositedTransformTarget(
                link: _layerLinkFor(block.id),
                child: content,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEditableBlock({
    required int index,
    required PageBlock block,
    required TextStyle style,
    required String hint,
    Widget? leading,
  }) {
    final colors = context.notion;
    final controller = _controllerFor(block);
    final focusNode = _focusFor(block);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ?leading,
        Expanded(
          child: Focus(
            onKeyEvent: (node, event) {
              if (event is! KeyDownEvent) return KeyEventResult.ignored;

              // Backspace on any empty block deletes that line cleanly —
              // never forces a stuck blank line or jumps to the upper level.
              if (event.logicalKey == LogicalKeyboardKey.backspace &&
                  controller.text.isEmpty) {
                _removeBlockAt(index);
                return KeyEventResult.handled;
              }

              // ArrowUp on line 0 moves cursor smoothly to the page title.
              if (event.logicalKey == LogicalKeyboardKey.arrowUp &&
                  index == 0 &&
                  controller.selection.baseOffset <= 0) {
                _titleFocus.requestFocus();
                _titleController.selection = TextSelection.collapsed(
                  offset: _titleController.text.length,
                );
                return KeyEventResult.handled;
              }

              // Enter inserts a new block below (Shift+Enter inserts newline).
              final isShift = HardwareKeyboard.instance.isShiftPressed;
              if (event.logicalKey == LogicalKeyboardKey.enter && !isShift) {
                if (_slashMenuBlockId == block.id) {
                  setState(() => _slashMenuBlockId = null);
                  return KeyEventResult.handled;
                }
                if ((block.type == PageBlockType.bullet ||
                        block.type == PageBlockType.todo) &&
                    controller.text.isEmpty) {
                  _convertBlock(index, PageBlockType.text, '');
                  return KeyEventResult.handled;
                }
                final nextType = (block.type == PageBlockType.bullet ||
                        block.type == PageBlockType.todo)
                    ? block.type
                    : PageBlockType.text;
                _insertBlockAfter(index, PageBlock.create(nextType));
                return KeyEventResult.handled;
              }

              return KeyEventResult.ignored;
            },
            child: TextField(
              key: index == 0
                  ? const Key('note_editor_textfield')
                  : ValueKey('block_${block.id}'),
              controller: controller,
              focusNode: focusNode,
              onChanged: (value) => _onBlockTextChanged(index, value),
              maxLines: null,
              minLines: 1,
              style: style,
              cursorColor: colors.accent,
              decoration: InputDecoration(
                hintText: hint,
                hintStyle: style.copyWith(color: colors.textTertiary),
                border: InputBorder.none,
                isCollapsed: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 2),
              ),
            ),
          ),
        ),
      ],
    );
  }

  List<PopupMenuEntry<_InsertChoice>> _buildInsertMenuItems(NotionColors colors) {
    return const [
      PopupMenuItem(
        key: Key('dots_action_page'),
        value: _InsertChoice.subpage,
        child: _InsertOptionRow(Icons.article_outlined, 'New page'),
      ),
      PopupMenuDivider(),
      PopupMenuItem(
        value: _InsertChoice.text,
        child: _InsertOptionRow(Icons.notes_rounded, 'Text'),
      ),
      PopupMenuItem(
        value: _InsertChoice.heading1,
        child: _InsertOptionRow(Icons.title_rounded, 'Heading 1'),
      ),
      PopupMenuItem(
        value: _InsertChoice.heading2,
        child: _InsertOptionRow(Icons.text_fields_rounded, 'Heading 2'),
      ),
      PopupMenuItem(
        value: _InsertChoice.heading3,
        child: _InsertOptionRow(Icons.text_decrease_rounded, 'Heading 3'),
      ),
      PopupMenuItem(
        value: _InsertChoice.bullet,
        child: _InsertOptionRow(Icons.format_list_bulleted_rounded, 'Bullet list'),
      ),
      PopupMenuItem(
        value: _InsertChoice.todo,
        child: _InsertOptionRow(Icons.check_box_outlined, 'To-do list'),
      ),
      PopupMenuItem(
        value: _InsertChoice.callout,
        child: _InsertOptionRow(Icons.lightbulb_outline_rounded, 'Callout'),
      ),
      PopupMenuItem(
        value: _InsertChoice.divider,
        child: _InsertOptionRow(Icons.horizontal_rule_rounded, 'Divider'),
      ),
      PopupMenuDivider(),
      PopupMenuItem(
        value: _InsertChoice.image,
        child: _InsertOptionRow(Icons.image_outlined, 'Add image'),
      ),
      PopupMenuItem(
        value: _InsertChoice.file,
        child: _InsertOptionRow(Icons.attach_file_rounded, 'Add file'),
      ),
    ];
  }
}

class _InsertOptionRow extends StatelessWidget {
  final IconData icon;
  final String label;
  const _InsertOptionRow(this.icon, this.label);

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    return Row(
      children: [
        Icon(icon, size: 16, color: colors.textSecondary),
        const SizedBox(width: 10),
        Text(
          label,
          style: NotionTheme.inter(size: 13.5, color: colors.textPrimary),
        ),
      ],
    );
  }
}

class _SlashCommandMenu extends StatelessWidget {
  final void Function(_InsertChoice) onSelect;
  final VoidCallback onDismiss;

  const _SlashCommandMenu({
    required this.onSelect,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    final options = const [
      (_InsertChoice.text, Icons.notes_rounded, 'Text', 'Plain free-form paragraph'),
      (_InsertChoice.heading1, Icons.title_rounded, 'Heading 1', 'Large section heading'),
      (_InsertChoice.heading2, Icons.text_fields_rounded, 'Heading 2', 'Medium section heading'),
      (_InsertChoice.heading3, Icons.text_decrease_rounded, 'Heading 3', 'Small section heading'),
      (_InsertChoice.bullet, Icons.format_list_bulleted_rounded, 'Bullet list', 'Simple bulleted list'),
      (_InsertChoice.todo, Icons.check_box_outlined, 'To-do list', 'Track tasks with checkboxes'),
      (_InsertChoice.callout, Icons.lightbulb_outline_rounded, 'Callout', 'Make writing stand out'),
      (_InsertChoice.divider, Icons.horizontal_rule_rounded, 'Divider', 'Visually divide blocks'),
      (_InsertChoice.image, Icons.image_outlined, 'Image', 'Import image directly onto page'),
      (_InsertChoice.file, Icons.attach_file_rounded, 'File', 'Attach any file in place'),
      (_InsertChoice.subpage, Icons.article_outlined, 'Page', 'Create a new page'),
    ];

    return Container(
      margin: const EdgeInsets.only(left: 44, top: 4, bottom: 8),
      constraints: const BoxConstraints(maxWidth: 310),
      decoration: BoxDecoration(
        color: colors.canvas,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.borderStrong),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.1),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 4),
            child: Row(
              children: [
                Text(
                  'INSERT BLOCK',
                  style: NotionTheme.inter(
                    size: 10.5,
                    weight: FontWeight.w600,
                    letterSpacing: 0.5,
                    color: colors.textTertiary,
                  ),
                ),
                const Spacer(),
                InkWell(
                  onTap: onDismiss,
                  child: Icon(Icons.close, size: 14, color: colors.textTertiary),
                ),
              ],
            ),
          ),
          for (final opt in options)
            InkWell(
              onTap: () => onSelect(opt.$1),
              hoverColor: colors.surfaceHover,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                child: Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: colors.calloutBg,
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: colors.border),
                      ),
                      child: Icon(opt.$2, size: 15, color: colors.textPrimary),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            opt.$3,
                            style: NotionTheme.inter(
                              size: 13.5,
                              weight: FontWeight.w500,
                              color: colors.textPrimary,
                              height: 1.2,
                            ),
                          ),
                          Text(
                            opt.$4,
                            style: NotionTheme.inter(
                              size: 11.5,
                              color: colors.textTertiary,
                              height: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 4),
        ],
      ),
    );
  }
}

class _EmbeddedImageBlock extends ConsumerStatefulWidget {
  final PageBlock block;
  final VaultItem? referencedItem;
  final Future<void> Function(VaultItem item) onOpenNested;
  final VoidCallback onRemove;

  const _EmbeddedImageBlock({
    required this.block,
    required this.referencedItem,
    required this.onOpenNested,
    required this.onRemove,
  });

  @override
  ConsumerState<_EmbeddedImageBlock> createState() =>
      _EmbeddedImageBlockState();
}

class _EmbeddedImageBlockState extends ConsumerState<_EmbeddedImageBlock> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    final storage = ref.watch(blobStorageProvider);
    final item = widget.referencedItem;

    File? imageFile;
    if (item?.blobHash != null) {
      try {
        imageFile = storage.getBlobFile(item!.blobHash!);
      } catch (_) {}
    }

    if (item == null || imageFile == null) {
      return Container(
        margin: const EdgeInsets.symmetric(vertical: 8),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: colors.calloutBg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: colors.border),
        ),
        child: Row(
          children: [
            Icon(Icons.broken_image_outlined, size: 18, color: colors.textTertiary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Image unavailable: ${widget.block.refName ?? 'Unknown'}',
                style: NotionTheme.inter(size: 13.5, color: colors.textSecondary),
              ),
            ),
            TextButton(
              onPressed: widget.onRemove,
              child: const Text('Remove'),
            ),
          ],
        ),
      );
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 10),
        child: Stack(
          children: [
            GestureDetector(
              onTap: () => _openLightbox(context, imageFile!, item.name),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.file(
                  imageFile,
                  fit: BoxFit.contain,
                  width: double.infinity,
                  errorBuilder: (_, _, _) => Container(
                    height: 120,
                    color: colors.calloutBg,
                    alignment: Alignment.center,
                    child: const Text('Unable to decode image'),
                  ),
                ),
              ),
            ),
            if (_hover)
              Positioned(
                top: 8,
                right: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Open as nested page',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.article_outlined,
                            size: 16, color: Colors.white),
                        onPressed: () => widget.onOpenNested(item),
                      ),
                      IconButton(
                        tooltip: 'View full size',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.fullscreen_rounded,
                            size: 17, color: Colors.white),
                        onPressed: () =>
                            _openLightbox(context, imageFile!, item.name),
                      ),
                      IconButton(
                        tooltip: 'Open externally',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.open_in_new_rounded,
                            size: 16, color: Colors.white),
                        onPressed: () =>
                            ref.read(openExternalCallbackProvider)(item),
                      ),
                      IconButton(
                        tooltip: 'Remove from page',
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.close_rounded,
                            size: 16, color: Colors.white),
                        onPressed: widget.onRemove,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _openLightbox(BuildContext context, File file, String title) {
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        backgroundColor: Colors.black,
        child: Stack(
          children: [
            InteractiveViewer(
              minScale: 0.2,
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
                      title,
                      style: NotionTheme.inter(
                        size: 14,
                        weight: FontWeight.w500,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: Colors.white),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmbeddedFileBlock extends ConsumerStatefulWidget {
  final PageBlock block;
  final VaultItem? referencedItem;
  final Future<void> Function(VaultItem item) onOpenNested;
  final VoidCallback onRemove;

  const _EmbeddedFileBlock({
    required this.block,
    required this.referencedItem,
    required this.onOpenNested,
    required this.onRemove,
  });

  @override
  ConsumerState<_EmbeddedFileBlock> createState() => _EmbeddedFileBlockState();
}

class _EmbeddedFileBlockState extends ConsumerState<_EmbeddedFileBlock> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    final item = widget.referencedItem;
    final label = item?.name ?? widget.block.refName ?? 'Attachment';

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: item == null ? null : () => widget.onOpenNested(item),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 6),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: _hover ? colors.surfaceHover : colors.calloutBg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: _hover ? colors.borderStrong : colors.border,
            ),
          ),
          child: Row(
            children: [
              Icon(
                isPdfMimeType(item?.mimeType)
                    ? Icons.picture_as_pdf_outlined
                    : Icons.insert_drive_file_outlined,
                size: 20,
                color: colors.textSecondary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: NotionTheme.inter(
                        size: 14,
                        weight: FontWeight.w500,
                        color: colors.textPrimary,
                      ),
                    ),
                    Text(
                      item == null
                          ? 'File not found locally'
                          : '${item.mimeType ?? 'File'} • ${formatBytes(item.sizeBytes)} • ${shortHash(item.blobHash, length: 10)}',
                      style: NotionTheme.inter(
                        size: 12,
                        color: colors.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              if (item != null)
                Icon(Icons.open_in_new_rounded,
                    size: 16, color: colors.textSecondary),
              if (_hover) ...[
                const SizedBox(width: 6),
                InkWell(
                  onTap: widget.onRemove,
                  child: Icon(Icons.close_rounded,
                      size: 16, color: colors.textTertiary),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniIconBtn extends StatelessWidget {
  final String tooltip;
  final IconData icon;
  final Color? color;
  final VoidCallback onTap;

  const _MiniIconBtn({
    required this.tooltip,
    required this.icon,
    required this.onTap,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          borderRadius: BorderRadius.circular(5),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Icon(icon, size: 16, color: color ?? colors.textSecondary),
          ),
        ),
      ),
    );
  }
}

class _NestedChildPageRow extends ConsumerStatefulWidget {
  final VaultItem item;
  final List<VaultItem> allItems;
  final VoidCallback onTap;

  const _NestedChildPageRow({
    required this.item,
    required this.allItems,
    required this.onTap,
  });

  @override
  ConsumerState<_NestedChildPageRow> createState() =>
      _NestedChildPageRowState();
}

class _NestedChildPageRowState extends ConsumerState<_NestedChildPageRow> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    final item = widget.item;
    final isNote = item.type == ItemType.note;
    final isFolder = item.type == ItemType.folder;
    final isLocalOnly = item.syncScope != SyncScope.both;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          // 30px margin + 8px horizontal padding = 38px (exact vertical alignment with title & text!)
          margin: const EdgeInsets.only(left: 30, top: 1, bottom: 1),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: _hover ? colors.surfaceHover : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            children: [
              Icon(
                isFolder
                    ? Icons.folder_outlined
                    : isNote
                        ? Icons.article_outlined
                        : isImageMimeType(item.mimeType)
                            ? Icons.image_outlined
                            : Icons.insert_drive_file_outlined,
                size: 16.5,
                color: colors.iconMuted,
              ),
              const SizedBox(width: 9),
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
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
              if (isLocalOnly && !_hover)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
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
                child: PopupMenuButton<String>(
                  tooltip: 'More options',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 165),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: Icon(
                        Icons.more_horiz_rounded,
                        size: 16,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
                  onSelected: (action) async {
                    if (action == 'rename') {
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
                    } else if (action == 'move') {
                      final dest = await showMoveItemDialog(
                        context,
                        item: item,
                        allItems: widget.allItems,
                      );
                      if (dest == null || dest.folderId == item.parentId) return;
                      await ref
                          .read(vaultServiceProvider)
                          .moveItem(item.id, dest.folderId);
                    } else if (action == 'sync') {
                      await triggerReEnableSync(context, ref, item);
                    } else if (action == 'delete') {
                      await triggerThreeWayDelete(context, ref, item);
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'rename', child: Text('Rename')),
                    const PopupMenuItem(value: 'move', child: Text('Move to…')),
                    if (isLocalOnly)
                      const PopupMenuItem(
                        value: 'sync',
                        child: Text('Re-enable sync'),
                      ),
                    const PopupMenuDivider(),
                    PopupMenuItem(
                      value: 'delete',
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

/// Floating Notion-style selection toolbar appearing above any block with an
/// active text selection so the user can turn a sentence into H1/H2/H3/list/etc.
class _SelectionFormatToolbar extends StatelessWidget {
  final PageBlockType activeType;
  final void Function(PageBlockType type) onTurnInto;

  const _SelectionFormatToolbar({
    required this.activeType,
    required this.onTurnInto,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.notion;
    final options = const [
      (PageBlockType.text, 'Text'),
      (PageBlockType.heading1, 'H1'),
      (PageBlockType.heading2, 'H2'),
      (PageBlockType.heading3, 'H3'),
      (PageBlockType.bullet, '• List'),
      (PageBlockType.todo, '☐ To-do'),
      (PageBlockType.callout, 'Callout'),
    ];

    return Container(
      key: const Key('selection_format_toolbar'),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
      decoration: BoxDecoration(
        color: colors.canvas,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colors.borderStrong),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.14),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final opt in options)
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                key: Key('turn_into_${opt.$1.name}'),
                behavior: HitTestBehavior.opaque,
                onTap: () => onTurnInto(opt.$1),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: activeType == opt.$1
                        ? colors.accentSoft
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    opt.$2,
                    style: NotionTheme.inter(
                      size: 12,
                      weight: activeType == opt.$1
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: activeType == opt.$1
                          ? colors.accent
                          : colors.textPrimary,
                      height: 1.15,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
