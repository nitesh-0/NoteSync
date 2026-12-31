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
  numbered,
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
  String? _focusedBlockId;
  String? _selectedRangeBlockId;
  String? _slashMenuBlockId;
  bool _allowSoftNewline = false;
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
      final incomingTitle = displayPageTitle(widget.item.name, isNote: true);
      if (oldWidget.item.name != widget.item.name &&
          incomingTitle != _lastSavedTitle &&
          !_titleFocus.hasFocus) {
        _lastSavedTitle = incomingTitle;
        _titleController.text = incomingTitle;
      }
      if (widget.item.blobHash != _lastSavedBlobHash &&
          !_isLoading &&
          ref.read(pageSaveStateProvider) != PageSaveState.unsaved &&
          ref.read(pageSaveStateProvider) != PageSaveState.saving) {
        _loadItem(widget.item, silent: true);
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

        final isMobile = Platform.isAndroid || Platform.isIOS;
        final maxOverlayWidth = MediaQuery.sizeOf(overlayContext).width - 24;

        return Positioned(
          child: CompositedTransformFollower(
            link: activeLink,
            showWhenUnlinked: false,
            targetAnchor: isMobile ? Alignment.bottomLeft : Alignment.topLeft,
            followerAnchor: isMobile ? Alignment.topLeft : Alignment.bottomLeft,
            offset: Offset(0, isMobile ? 8 : -6),
            child: Align(
              alignment: isMobile ? Alignment.topLeft : Alignment.bottomLeft,
              child: TextFieldTapRegion(
                child: Material(
                  type: MaterialType.transparency,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: maxOverlayWidth > 120 ? maxOverlayWidth : 120,
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: _SelectionFormatToolbar(
                        activeType: activeBlock.type,
                        activeColor: activeBlock.color,
                        onTurnInto: (newType) {
                          final currentText =
                              _controllers[activeBlock.id]?.text ??
                                  activeBlock.text;
                          // Clicking an already-active format toggles back to Text.
                          final targetType = (newType != PageBlockType.text &&
                                  activeBlock.type == newType)
                              ? PageBlockType.text
                              : newType;
                          _convertBlock(activeIdx, targetType, currentText);
                        },
                        onSelectColor: (newColor) {
                          setState(() {
                            _blocks[activeIdx] = newColor == null
                                ? _blocks[activeIdx].copyWith(clearColor: true)
                                : _blocks[activeIdx].copyWith(color: newColor);
                          });
                          _toolbarOverlay?.markNeedsBuild();
                          _scheduleContentSave();
                        },
                      ),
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
          if (_focusedBlockId == block.id) {
            setState(() => _focusedBlockId = null);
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

  Future<void> _loadItem(VaultItem item, {bool silent = false}) async {
    final gen = ++_loadGeneration;
    _saveTimer?.cancel();
    _titleTimer?.cancel();
    final displayedTitle = displayPageTitle(item.name, isNote: true);
    if (!silent) {
      setState(() {
        _activeItemId = item.id;
        _isLoading = true;
        _loadError = null;
        _slashMenuBlockId = null;
        _lastSavedTitle = displayedTitle;
        _titleController.text = displayedTitle;
      });
      _setSaveState(PageSaveState.saved);
    } else {
      _activeItemId = item.id;
    }

    try {
      final allItemsNow = await ref.read(vaultDaoProvider).getAllItems();
      final text = await ref.read(vaultServiceProvider).loadNoteContent(item);
      if (!mounted || gen != _loadGeneration) return;

      final hasChildren = allItemsNow.any((e) => e.parentId == item.id);
      final parsed = (text.isEmpty && hasChildren)
          ? <PageBlock>[]
          : PageDocument.parse(text);

      // Ensure any direct child item attached to this page (pages, folders,
      // images, or files) lives inside `_blocks` so clicking below it always
      // inserts a new line directly BELOW it — never above it.
      final embeddedIds = {
        for (final b in parsed)
          if (b.refItemId != null && b.refItemId!.isNotEmpty) b.refItemId!,
      };
      for (final child in allItemsNow) {
        if (child.parentId == item.id && !embeddedIds.contains(child.id)) {
          if (child.type == ItemType.file && isImageMimeType(child.mimeType)) {
            parsed.add(
              PageBlock.create(
                PageBlockType.image,
                refItemId: child.id,
                refName: child.name,
              ),
            );
          } else {
            parsed.add(
              PageBlock.create(
                PageBlockType.file,
                refItemId: child.id,
                refName: child.name,
              ),
            );
          }
          embeddedIds.add(child.id);
        }
      }

      // Compute canonical serialized baseline from `parsed` (including any
      // display-adopted child images) so opening an unmodified page NEVER
      // marks it dirty or bumps `version` (which caused phantom conflicts!).
      final canonicalBaseline = PageDocument.serialize(parsed);

      if (silent &&
          canonicalBaseline == _lastSavedSerialized &&
          displayedTitle == _lastSavedTitle) {
        _lastSavedBlobHash = item.blobHash;
        return;
      }

      _disposeBlockControllers();
      for (final block in parsed) {
        _controllerFor(block);
        _focusFor(block);
      }

      setState(() {
        _blocks = parsed;
        _lastSavedSerialized = canonicalBaseline;
        _lastSavedBlobHash = item.blobHash;
        if (!silent || !_titleFocus.hasFocus) {
          _lastSavedTitle = displayedTitle;
          _titleController.text = displayedTitle;
        }
        _isLoading = false;
        _loadError = null;
      });

      if (!silent && ref.read(autoFocusTitleItemIdProvider) == item.id) {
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
      if (!silent) {
        setState(() {
          _isLoading = false;
          _loadError = 'Unable to open this page: $e';
        });
      }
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
      _lastSavedTitle = displayPageTitle(updated.name, isNote: true);
      _setSaveState(PageSaveState.saved);
      ref.read(syncSchedulerProvider).scheduleDebouncedSync();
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

  bool _isEditableBlock(PageBlock block) {
    return block.type != PageBlockType.divider &&
        block.type != PageBlockType.image &&
        block.type != PageBlockType.file;
  }

  void _focusBlockAt(int targetIndex, {required bool toEnd}) {
    if (targetIndex < 0 || targetIndex >= _blocks.length) return;
    final target = _blocks[targetIndex];
    if (!_isEditableBlock(target)) return;
    final ctrl = _controllerFor(target);
    final fn = _focusFor(target);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controllers.containsKey(target.id)) return;
      final offset = toEnd ? ctrl.text.length : 0;
      fn.requestFocus();
      ctrl.selection = TextSelection.collapsed(offset: offset);
    });
  }

  /// Splits pasted multi-line text or Android soft-keyboard Enter into proper
  /// Notion blocks cleanly (preserving cursor position).
  void _splitBlockOnNewlines(int index, String rawValue) {
    final normalized = rawValue.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final parts = normalized.split('\n');
    final block = _blocks[index];
    final currentCtrl = _controllerFor(block);

    // Detect single Enter at start of a written line (e.g. Android IME):
    // `"\nHello"` -> insert blank line ABOVE and keep cursor on "Hello".
    if (parts.length == 2 && parts[0].isEmpty && parts[1].isNotEmpty) {
      final aboveType = (block.type == PageBlockType.bullet ||
              block.type == PageBlockType.numbered)
          ? block.type
          : PageBlockType.text;
      final above = PageBlock.create(aboveType);
      currentCtrl.value = TextEditingValue(
        text: parts[1],
        selection: const TextSelection.collapsed(offset: 0),
      );
      setState(() {
        _blocks[index] = block.copyWith(text: parts[1]);
        _blocks.insert(index, above);
        _controllerFor(above);
        _focusFor(above);
        _slashMenuBlockId = null;
      });
      _scheduleContentSave();
      return;
    }

    final firstText = parts.first;
    final nextType = (block.type == PageBlockType.bullet ||
            block.type == PageBlockType.numbered)
        ? block.type
        : PageBlockType.text;

    currentCtrl.value = TextEditingValue(
      text: firstText,
      selection: TextSelection.collapsed(offset: firstText.length),
    );
    final inserted = <PageBlock>[
      for (var i = 1; i < parts.length; i++)
        PageBlock.create(nextType, text: parts[i]),
    ];

    setState(() {
      _blocks[index] = block.copyWith(text: firstText);
      _blocks.insertAll(index + 1, inserted);
      for (final b in inserted) {
        _controllerFor(b);
        _focusFor(b);
      }
      _slashMenuBlockId = null;
    });
    _focusBlockAt(index + inserted.length, toEnd: false);
    _scheduleContentSave();
  }

  /// Notion-style Backspace at cursor offset 0:
  /// 1) Formatted block -> revert format to plain text first (keeps text).
  /// 2) Previous block is empty text -> delete empty line above & move up.
  /// 3) Previous block is non-empty editable -> merge upward at join point.
  /// 4) Previous block is divider -> remove divider.
  /// 5) Empty block at index 0 -> delete line without jumping to title.
  void _handleBackspaceAtStart(int index) {
    final block = _blocks[index];
    final currentText = _controllers[block.id]?.text ?? block.text;

    // Step 1: Revert formatted block back to plain text first (keep text).
    if (block.type != PageBlockType.text &&
        (currentText.isNotEmpty || index > 0)) {
      _convertBlock(index, PageBlockType.text, currentText);
      final ctrl = _controllerFor(_blocks[index]);
      ctrl.selection = const TextSelection.collapsed(offset: 0);
      return;
    }

    // Step 2: Empty plain text block deletes cleanly.
    if (currentText.isEmpty) {
      _removeBlockAt(index);
      return;
    }

    // Step 3: Non-empty block at very top of page has nothing above to merge into.
    if (index == 0) return;

    final prev = _blocks[index - 1];
    final prevText = _controllers[prev.id]?.text ?? prev.text;

    // Step 4: Empty line above -> remove it so this line moves right up.
    if (prev.type == PageBlockType.text && prevText.isEmpty) {
      _disposeSingleBlock(prev);
      setState(() {
        _blocks.removeAt(index - 1);
        _slashMenuBlockId = null;
      });
      _focusBlockAt(index - 1, toEnd: false);
      _scheduleContentSave();
      return;
    }

    // Step 5: Divider above -> remove divider cleanly.
    if (prev.type == PageBlockType.divider) {
      _disposeSingleBlock(prev);
      setState(() {
        _blocks.removeAt(index - 1);
        _slashMenuBlockId = null;
      });
      _focusBlockAt(index - 1, toEnd: false);
      _scheduleContentSave();
      return;
    }

    // Step 5b: Image above with empty top offset -> collapse that top space.
    if (prev.type == PageBlockType.image && (prev.topOffset ?? 0) > 0) {
      setState(() {
        _blocks[index - 1] = PageBlock(
          id: prev.id,
          type: prev.type,
          text: prev.text,
          checked: prev.checked,
          refItemId: prev.refItemId,
          refName: prev.refName,
          width: prev.width,
          height: prev.height,
          leftOffset: prev.leftOffset,
          topOffset: 0,
        );
      });
      _scheduleContentSave();
      return;
    }

    // Step 6: Editable line above -> merge upward and place cursor at join point.
    if (_isEditableBlock(prev)) {
      final joinOffset = prevText.length;
      final merged = '$prevText$currentText';
      final prevCtrl = _controllerFor(prev);
      _disposeSingleBlock(block);
      prevCtrl.value = TextEditingValue(
        text: merged,
        selection: TextSelection.collapsed(offset: joinOffset),
      );
      setState(() {
        _blocks[index - 1] = prev.copyWith(text: merged);
        _blocks.removeAt(index);
        _focusedBlockId = prev.id;
        _slashMenuBlockId = null;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_controllers.containsKey(prev.id)) return;
        _focusFor(prev).requestFocus();
        prevCtrl.selection = TextSelection.collapsed(offset: joinOffset);
      });
      _scheduleContentSave();
    }
  }

  /// Notion-style forward Delete at the very end of an editable block:
  /// pulls the next line up (or deletes it if empty).
  void _handleForwardDeleteAtEnd(int index) {
    if (index >= _blocks.length - 1) return;
    final current = _blocks[index];
    final next = _blocks[index + 1];
    final currentText = _controllers[current.id]?.text ?? current.text;
    final nextText = _controllers[next.id]?.text ?? next.text;

    if ((next.type == PageBlockType.text && nextText.isEmpty) ||
        next.type == PageBlockType.divider) {
      _disposeSingleBlock(next);
      setState(() {
        _blocks.removeAt(index + 1);
        _slashMenuBlockId = null;
      });
      _scheduleContentSave();
      return;
    }

    if (_isEditableBlock(next)) {
      final joinOffset = currentText.length;
      final merged = '$currentText$nextText';
      final ctrl = _controllerFor(current);
      _disposeSingleBlock(next);
      ctrl.value = TextEditingValue(
        text: merged,
        selection: TextSelection.collapsed(offset: joinOffset),
      );
      setState(() {
        _blocks[index] = current.copyWith(text: merged);
        _blocks.removeAt(index + 1);
        _slashMenuBlockId = null;
      });
      _scheduleContentSave();
    }
  }

  void _disposeSingleBlock(PageBlock removed) {
    _controllers.remove(removed.id)?.dispose();
    _focusNodes.remove(removed.id)?.dispose();
    _layerLinks.remove(removed.id);
    if (_focusedBlockId == removed.id) _focusedBlockId = null;
    if (_selectedRangeBlockId == removed.id) {
      _selectedRangeBlockId = null;
      _removeToolbarOverlay();
    }
  }

  void _onBlockTextChanged(int index, String value) {
    if (_allowSoftNewline) {
      _allowSoftNewline = false;
    } else if (value.contains('\n')) {
      _splitBlockOnNewlines(index, value);
      return;
    }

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
      if (value.startsWith('1. ')) {
        _convertBlock(index, PageBlockType.numbered, value.substring(3));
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

    final emptyChanged = block.text.isEmpty != value.isEmpty;
    _blocks[index] = block.copyWith(text: value);
    if (emptyChanged) {
      setState(() {});
    }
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
    });
    _disposeSingleBlock(removed);

    if (hadPrev && _blocks.isNotEmpty) {
      for (var i = index - 1; i >= 0; i--) {
        if (_isEditableBlock(_blocks[i])) {
          _focusBlockAt(i, toEnd: true);
          break;
        }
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
      final parentItem = widget.item;
      final vaultService = ref.read(vaultServiceProvider);
      final page = await vaultService.createUntitledPage(parentId: parentItem.id);
      final pageBlock = PageBlock.create(
        PageBlockType.file,
        refItemId: page.id,
        refName: page.name,
      );
      final updatedBlocks = List<PageBlock>.from(_blocks);
      final insertIdx =
          (afterIndex >= 0 && afterIndex < updatedBlocks.length)
              ? afterIndex
              : updatedBlocks.length - 1;
      if (replaceEmpty &&
          insertIdx >= 0 &&
          updatedBlocks[insertIdx].type == PageBlockType.text &&
          (updatedBlocks[insertIdx].text.isEmpty ||
              updatedBlocks[insertIdx].text == '/')) {
        updatedBlocks[insertIdx] = pageBlock;
      } else {
        updatedBlocks.insert(insertIdx + 1, pageBlock);
      }
      final serialized = PageDocument.serialize(updatedBlocks);
      if (mounted) {
        setState(() {
          _blocks = updatedBlocks;
          _lastSavedSerialized = serialized;
          _slashMenuBlockId = null;
        });
      }
      // Switch selection immediately (same turn as createUntitledPage) so the
      // new page's title field is active right away, then persist the parent's
      // inline page link block.
      ref.read(expandedFoldersProvider.notifier).expand(parentItem.id);
      ref.read(autoFocusTitleItemIdProvider.notifier).request(page.id);
      ref.read(selectedFolderIdProvider.notifier).select(null);
      ref.read(selectedItemIdProvider.notifier).select(page.id);
      await vaultService.saveNoteContent(
        itemId: parentItem.id,
        content: serialized,
      );
      return;
    }

    final type = switch (choice) {
      _InsertChoice.text => PageBlockType.text,
      _InsertChoice.heading1 => PageBlockType.heading1,
      _InsertChoice.heading2 => PageBlockType.heading2,
      _InsertChoice.heading3 => PageBlockType.heading3,
      _InsertChoice.bullet => PageBlockType.bullet,
      _InsertChoice.numbered => PageBlockType.numbered,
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

  void _focusLastEditableOrAppend([
    List<VaultItem> unembeddedChildren = const [],
  ]) {
    // If any child pages/files arrived via sync and aren't in `_blocks` yet,
    // adopt them FIRST so the new line is guaranteed to appear BELOW them.
    if (unembeddedChildren.isNotEmpty) {
      final existingIds = {
        for (final b in _blocks)
          if (b.refItemId != null && b.refItemId!.isNotEmpty) b.refItemId!,
      };
      final newChildBlocks = <PageBlock>[];
      for (final child in unembeddedChildren) {
        if (!existingIds.contains(child.id)) {
          newChildBlocks.add(
            PageBlock.create(
              (child.type == ItemType.file && isImageMimeType(child.mimeType))
                  ? PageBlockType.image
                  : PageBlockType.file,
              refItemId: child.id,
              refName: child.name,
            ),
          );
          existingIds.add(child.id);
        }
      }
      if (newChildBlocks.isNotEmpty) {
        final fresh = PageBlock.create(PageBlockType.text);
        setState(() {
          _blocks.addAll(newChildBlocks);
          _blocks.add(fresh);
          _slashMenuBlockId = null;
        });
        _controllerFor(fresh);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _focusFor(fresh).requestFocus();
        });
        _scheduleContentSave();
        return;
      }
    }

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
    // any page, image, file, divider, or written line!) and focus it.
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
          final isCompact = constraints.maxWidth < 600;
          final gutterWidth = isCompact ? 26.0 : 38.0;
          // On phone/compact screens balance left (paddingLeft + gutter) and
          // right padding so text sits symmetrically centered.
          final paddingLeft = isCompact
              ? 2.0
              : (constraints.maxWidth > 1100 ? 48.0 : 32.0);
          final paddingRight = isCompact
              ? (paddingLeft + gutterWidth)
              : (constraints.maxWidth > 1100 ? 48.0 : 32.0);

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _focusLastEditableOrAppend(directChildren),
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                paddingLeft,
                isCompact ? 32 : 52,
                paddingRight,
                160,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (constraints.maxHeight -
                          (isCompact ? 32 : 52) -
                          160)
                      .clamp(0.0, double.infinity),
                ),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 900),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Big Notion page title — edits live, zero modal popups!
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            SizedBox(width: gutterWidth),
                            Expanded(
                              child: TextField(
                                key: const Key('page_title_field'),
                                controller: _titleController,
                                focusNode: _titleFocus,
                                onChanged: _onTitleChanged,
                                onSubmitted: (_) => _focusFirstBlock(),
                                maxLines: 1,
                                textInputAction: TextInputAction.next,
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
                          _buildBlockRow(
                            i,
                            _blocks[i],
                            itemsById,
                            allItems: allItems,
                            gutterWidth: gutterWidth,
                          ),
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

                        // Any un-adopted child pages/files that just arrived from sync
                        if (directChildren.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          for (final child in directChildren)
                            if (!(child.type == ItemType.file &&
                                isImageMimeType(child.mimeType)))
                              _NestedChildPageRow(
                                item: child,
                                allItems: allItems,
                                leftMargin: gutterWidth,
                                onTap: () async {
                                  await flushPendingSave();
                                  ref
                                      .read(selectedFolderIdProvider.notifier)
                                      .select(
                                        child.type == 'folder'
                                            ? child.id
                                            : null,
                                      );
                                  ref
                                      .read(selectedItemIdProvider.notifier)
                                      .select(
                                        child.type == 'folder'
                                            ? null
                                            : child.id,
                                      );
                                },
                              ),
                        ],

                        // Clickable writing runway below the last block
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () =>
                              _focusLastEditableOrAppend(directChildren),
                          child: const SizedBox(height: 220),
                        ),
                      ],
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

  void _focusFirstBlock() {
    unawaited(_flushTitleSave());
    if (_blocks.isNotEmpty) {
      final first = _blocks.first;
      final firstText = _controllers[first.id]?.text ?? first.text;
      if (first.type == PageBlockType.text && firstText.isEmpty) {
        _focusFor(first).requestFocus();
        return;
      }
    }
    _insertBlockAfter(-1, PageBlock.create(PageBlockType.text));
  }

  Widget _buildBlockRow(
    int index,
    PageBlock block,
    Map<String, VaultItem> itemsById, {
    required List<VaultItem> allItems,
    double gutterWidth = 38.0,
  }) {
    final colors = context.notion;

    Widget content;
    switch (block.type) {
      case PageBlockType.divider:
        content = Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Divider(color: colors.borderStrong, height: 1),
        );
      case PageBlockType.image:
        final refImage =
            block.refItemId != null ? itemsById[block.refItemId!] : null;
        content = _EmbeddedImageBlock(
          block: block,
          referencedItem: refImage,
          onOpenNested: (fileItem) async {
            await flushPendingSave();
            ref.read(selectedFolderIdProvider.notifier).select(null);
            ref.read(selectedItemIdProvider.notifier).select(fileItem.id);
          },
          onRemove: () async {
            if (refImage == null) {
              _removeBlockAt(index);
              await flushPendingSave();
              return;
            }
            final deletedLocally =
                await triggerThreeWayDelete(context, ref, refImage);
            if (deletedLocally && mounted) {
              final currentIdx = _blocks.indexWhere((b) => b.id == block.id);
              if (currentIdx != -1) {
                _removeBlockAt(currentIdx);
                await flushPendingSave();
              }
            }
          },
          onResize: ({
            required double width,
            double? height,
            double? left,
            double? top,
          }) {
            final topSpace = top ?? 0.0;
            final currentIdx = _blocks.indexWhere((b) => b.id == block.id);
            if (currentIdx == -1) return;
            final updatedImg = PageBlock(
              id: block.id,
              type: block.type,
              text: block.text,
              checked: block.checked,
              refItemId: block.refItemId,
              refName: block.refName,
              width: width,
              height: height,
              leftOffset: left,
              topOffset: 0,
            );
            setState(() {
              _blocks[currentIdx] = updatedImg;
              if (topSpace >= 20) {
                final lineCount = (topSpace / 32).round().clamp(1, 20);
                final emptyLines = [
                  for (var i = 0; i < lineCount; i++)
                    PageBlock.create(PageBlockType.text),
                ];
                _blocks.insertAll(currentIdx, emptyLines);
                for (final line in emptyLines) {
                  _controllerFor(line);
                  _focusFor(line);
                }
              }
            });
            _scheduleContentSave();
          },
          onConvertTopGapToLine: () {
            final currentIdx = _blocks.indexWhere((b) => b.id == block.id);
            if (currentIdx == -1) return;
            final existingTop = _blocks[currentIdx].topOffset ?? 0.0;
            final lineCount = (existingTop / 32).round().clamp(1, 20);
            final emptyLines = [
              for (var i = 0; i < lineCount; i++)
                PageBlock.create(PageBlockType.text),
            ];
            final updatedImg = PageBlock(
              id: block.id,
              type: block.type,
              text: block.text,
              checked: block.checked,
              refItemId: block.refItemId,
              refName: block.refName,
              width: block.width,
              height: block.height,
              leftOffset: block.leftOffset,
              topOffset: 0,
            );
            setState(() {
              _blocks[currentIdx] = updatedImg;
              _blocks.insertAll(currentIdx, emptyLines);
              for (final line in emptyLines) {
                _controllerFor(line);
                _focusFor(line);
              }
            });
            _focusBlockAt(currentIdx + emptyLines.length - 1, toEnd: false);
            _scheduleContentSave();
          },
        );
      case PageBlockType.file:
        final refFile =
            block.refItemId != null ? itemsById[block.refItemId!] : null;
        if (refFile != null &&
            (refFile.type == ItemType.note ||
                refFile.type == ItemType.folder)) {
          content = _NestedChildPageRow(
            item: refFile,
            allItems: allItems,
            leftMargin: 0,
            onTap: () async {
              await flushPendingSave();
              ref.read(selectedFolderIdProvider.notifier).select(
                    refFile.type == ItemType.folder ? refFile.id : null,
                  );
              ref.read(selectedItemIdProvider.notifier).select(
                    refFile.type == ItemType.folder ? null : refFile.id,
                  );
            },
            onRemovedFromParent: () {
              if (!mounted) return;
              final currentIdx = _blocks.indexWhere((b) => b.id == block.id);
              if (currentIdx != -1) {
                _removeBlockAt(currentIdx);
                unawaited(flushPendingSave());
              }
            },
          );
        } else {
          content = _EmbeddedFileBlock(
            block: block,
            referencedItem: refFile,
            onOpenNested: (fileItem) async {
              await flushPendingSave();
              ref.read(selectedFolderIdProvider.notifier).select(null);
              ref.read(selectedItemIdProvider.notifier).select(fileItem.id);
            },
            onRemove: () async {
              if (refFile == null) {
                _removeBlockAt(index);
                await flushPendingSave();
                return;
              }
              final deletedLocally =
                  await triggerThreeWayDelete(context, ref, refFile);
              if (deletedLocally && mounted) {
                final currentIdx = _blocks.indexWhere((b) => b.id == block.id);
                if (currentIdx != -1) {
                  _removeBlockAt(currentIdx);
                  await flushPendingSave();
                }
              }
            },
          );
        }
      case PageBlockType.todo:
        // Legacy to-do blocks render as plain text (to-do option removed).
        content = _buildEditableBlock(
          index: index,
          block: block,
          style: NotionTheme.inter(
            size: 15.5,
            height: 1.65,
            color: _resolveBlockTextColor(block.color, colors),
          ),
          hint: '',
        );
      case PageBlockType.numbered:
        var numOrder = 1;
        for (var i = index - 1; i >= 0; i--) {
          if (_blocks[i].type == PageBlockType.numbered) {
            numOrder++;
          } else {
            break;
          }
        }
        final textColor = _resolveBlockTextColor(block.color, colors);
        content = _buildEditableBlock(
          index: index,
          block: block,
          style: NotionTheme.inter(
            size: 15.5,
            height: 1.65,
            color: textColor,
          ),
          hint: 'List item',
          leading: SizedBox(
            height: 30,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.only(left: 2, right: 8),
                child: Text(
                  '$numOrder.',
                  style: NotionTheme.inter(
                    size: 15,
                    weight: FontWeight.w500,
                    height: 1.0,
                    color: colors.textSecondary,
                  ),
                ),
              ),
            ),
          ),
        );
      case PageBlockType.bullet:
        final textColor = _resolveBlockTextColor(block.color, colors);
        content = _buildEditableBlock(
          index: index,
          block: block,
          style: NotionTheme.inter(
            size: 15.5,
            height: 1.65,
            color: textColor,
          ),
          hint: 'List item',
          leading: SizedBox(
            height: 30,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.only(left: 6, right: 11),
                child: Container(
                  width: 5.5,
                  height: 5.5,
                  decoration: BoxDecoration(
                    color: textColor,
                    shape: BoxShape.circle,
                  ),
                ),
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
              color: _resolveBlockTextColor(block.color, colors),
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
              color: _resolveBlockTextColor(block.color, colors),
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
              color: _resolveBlockTextColor(block.color, colors),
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
              color: _resolveBlockTextColor(block.color, colors),
            ),
            hint: 'Callout note…',
            leading: SizedBox(
              height: 28,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.only(right: 10),
                  child: Icon(
                    Icons.lightbulb_outline_rounded,
                    size: 18,
                    color: colors.textSecondary,
                  ),
                ),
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
            color: _resolveBlockTextColor(block.color, colors),
          ),
          hint: index == 0 ? "Write anything, or type '/' …" : '',
        );
    }

    final currentText = _controllers[block.id]?.text ?? block.text;
    final isEmptyTextLine =
        block.type == PageBlockType.text && currentText.isEmpty;
    final showDots = isEmptyTextLine && _focusedBlockId == block.id;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
            // Show 9-dots handle ONLY on a clicked/focused empty text line;
            // completely invisible everywhere else.
            SizedBox(
              width: gutterWidth,
              child: isEmptyTextLine
                  ? Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: AnimatedOpacity(
                        opacity: showDots ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 110),
                        child: IgnorePointer(
                          ignoring: !showDots,
                          child: PopupMenuButton<_InsertChoice>(
                            key: index == 0 ? const Key('page_dots_menu') : null,
                            tooltip: 'Insert',
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(minWidth: 215),
                            child: MouseRegion(
                              cursor: SystemMouseCursors.click,
                              child: Padding(
                                padding: const EdgeInsets.all(4),
                                child: Icon(
                                  Icons.apps_rounded,
                                  size: 17,
                                  color: colors.textPrimary,
                                ),
                              ),
                            ),
                            onSelected: (choice) => _handleInsertChoice(
                              index,
                              choice,
                              replaceEmpty: true,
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
                    )
                  : const SizedBox.shrink(),
            ),
            Expanded(
              child: CompositedTransformTarget(
                link: _layerLinkFor(block.id),
                child: content,
              ),
            ),
        ],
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
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        ?leading,
        Expanded(
          child: Focus(
            onKeyEvent: (node, event) {
              if (event is! KeyDownEvent) return KeyEventResult.ignored;

              final sel = controller.selection;
              final text = controller.text;
              final isCollapsedAtStart =
                  sel.isValid && sel.isCollapsed && sel.baseOffset == 0;
              final isCollapsedAtEnd = sel.isValid &&
                  sel.isCollapsed &&
                  sel.baseOffset == text.length;

              // Backspace at start of any block (empty OR written):
              // reverts format, deletes empty line above, or merges upward.
              if (event.logicalKey == LogicalKeyboardKey.backspace &&
                  (text.isEmpty || isCollapsedAtStart)) {
                _handleBackspaceAtStart(index);
                return KeyEventResult.handled;
              }

              // Forward Delete at end of block pulls next block upward.
              if (event.logicalKey == LogicalKeyboardKey.delete &&
                  isCollapsedAtEnd) {
                if (index < _blocks.length - 1) {
                  _handleForwardDeleteAtEnd(index);
                  return KeyEventResult.handled;
                }
              }

              // ArrowUp / ArrowLeft across block boundaries.
              if ((event.logicalKey == LogicalKeyboardKey.arrowUp ||
                      event.logicalKey == LogicalKeyboardKey.arrowLeft) &&
                  isCollapsedAtStart) {
                for (var i = index - 1; i >= 0; i--) {
                  if (_isEditableBlock(_blocks[i])) {
                    _focusBlockAt(i, toEnd: true);
                    return KeyEventResult.handled;
                  }
                }
                if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                  _titleFocus.requestFocus();
                  _titleController.selection = TextSelection.collapsed(
                    offset: _titleController.text.length,
                  );
                  return KeyEventResult.handled;
                }
              }

              // ArrowDown / ArrowRight across block boundaries.
              if ((event.logicalKey == LogicalKeyboardKey.arrowDown ||
                      event.logicalKey == LogicalKeyboardKey.arrowRight) &&
                  isCollapsedAtEnd) {
                for (var i = index + 1; i < _blocks.length; i++) {
                  if (_isEditableBlock(_blocks[i])) {
                    _focusBlockAt(i, toEnd: false);
                    return KeyEventResult.handled;
                  }
                }
              }

              // Shift+Enter inserts a soft newline inside the same block.
              final isShift = HardwareKeyboard.instance.isShiftPressed;
              if (event.logicalKey == LogicalKeyboardKey.enter && isShift) {
                _allowSoftNewline = true;
                return KeyEventResult.ignored;
              }

              // Enter splits at cursor (start -> new line above; middle -> split;
              // end/empty -> new line below).
              if (event.logicalKey == LogicalKeyboardKey.enter && !isShift) {
                if (_slashMenuBlockId == block.id) {
                  setState(() => _slashMenuBlockId = null);
                  return KeyEventResult.handled;
                }
                if ((block.type == PageBlockType.bullet ||
                        block.type == PageBlockType.numbered) &&
                    controller.text.isEmpty) {
                  _convertBlock(index, PageBlockType.text, '');
                  return KeyEventResult.handled;
                }
                final nextType = (block.type == PageBlockType.bullet ||
                        block.type == PageBlockType.numbered)
                    ? block.type
                    : PageBlockType.text;

                final start = sel.isValid ? sel.start.clamp(0, text.length) : text.length;
                final end = sel.isValid ? sel.end.clamp(0, text.length) : text.length;

                if (start == 0 && end == 0 && text.isNotEmpty) {
                  // Cursor at the very beginning: insert an empty line ABOVE
                  // and push this line down, keeping cursor at start of this line.
                  final above = PageBlock.create(nextType);
                  setState(() {
                    _blocks.insert(index, above);
                    _controllerFor(above);
                    _focusFor(above);
                    _slashMenuBlockId = null;
                  });
                  _scheduleContentSave();
                } else if (end < text.length) {
                  // Cursor in the middle (or selection): split cleanly.
                  final before = text.substring(0, start);
                  final after = text.substring(end);
                  final newBlock = PageBlock.create(nextType, text: after);
                  controller.value = TextEditingValue(
                    text: before,
                    selection: TextSelection.collapsed(offset: before.length),
                  );
                  setState(() {
                    _blocks[index] = _blocks[index].copyWith(text: before);
                    _blocks.insert(index + 1, newBlock);
                    final nextCtrl = _controllerFor(newBlock);
                    nextCtrl.selection = const TextSelection.collapsed(offset: 0);
                    _slashMenuBlockId = null;
                  });
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) _focusFor(newBlock).requestFocus();
                  });
                  _scheduleContentSave();
                } else {
                  _insertBlockAfter(index, PageBlock.create(nextType));
                }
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
        value: _InsertChoice.numbered,
        child: _InsertOptionRow(Icons.format_list_numbered_rounded, 'Numbered list'),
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
      (_InsertChoice.numbered, Icons.format_list_numbered_rounded, 'Numbered list', 'List with numbering'),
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

typedef _ImageResizeCallback = void Function({
  required double width,
  double? height,
  double? left,
  double? top,
});

class _EmbeddedImageBlock extends ConsumerStatefulWidget {
  final PageBlock block;
  final VaultItem? referencedItem;
  final Future<void> Function(VaultItem item) onOpenNested;
  final VoidCallback onRemove;
  final _ImageResizeCallback onResize;
  final VoidCallback onConvertTopGapToLine;

  const _EmbeddedImageBlock({
    required this.block,
    required this.referencedItem,
    required this.onOpenNested,
    required this.onRemove,
    required this.onResize,
    required this.onConvertTopGapToLine,
  });

  @override
  ConsumerState<_EmbeddedImageBlock> createState() =>
      _EmbeddedImageBlockState();
}

class _EmbeddedImageBlockState extends ConsumerState<_EmbeddedImageBlock> {
  final GlobalKey _imageBoxKey = GlobalKey();
  bool _hover = false;
  bool _showControls = false;
  bool _dragging = false;
  double? _dragWidth;
  double? _dragHeight;
  double? _dragLeft;
  double? _dragTop;

  double? _measureCurrentHeight() {
    final renderBox =
        _imageBoxKey.currentContext?.findRenderObject() as RenderBox?;
    if (renderBox != null && renderBox.hasSize) {
      return renderBox.size.height;
    }
    return null;
  }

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

    final file = imageFile;
    final showHandles = _hover || _showControls || _dragging;

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        const minWidth = 80.0;
        const minHeight = 60.0;
        const maxHeight = 1200.0;

        final currentLeft = (_dragLeft ?? widget.block.leftOffset ?? 0.0)
            .clamp(0.0, (maxWidth - minWidth).clamp(0.0, maxWidth));
        final currentTop =
            (_dragTop ?? widget.block.topOffset ?? 0.0).clamp(0.0, maxHeight);
        final availableWidth = (maxWidth - currentLeft).clamp(minWidth, maxWidth);
        final currentWidth =
            (_dragWidth ?? widget.block.width ?? availableWidth)
                .clamp(minWidth, availableWidth);
        final currentHeight = _dragHeight ?? widget.block.height;

        void commitResize() {
          final finalWidth = _dragWidth ?? currentWidth;
          final finalHeight = _dragHeight ?? widget.block.height;
          final finalLeft = _dragLeft ?? currentLeft;
          final finalTop = _dragTop ?? currentTop;
          setState(() {
            _dragging = false;
            _dragWidth = null;
            _dragHeight = null;
            _dragLeft = null;
            _dragTop = null;
          });
          widget.onResize(
            width: finalWidth.clamp(minWidth, maxWidth),
            height: finalHeight?.clamp(minHeight, maxHeight),
            left: finalLeft.clamp(0.0, maxWidth - minWidth),
            top: finalTop.clamp(0.0, maxHeight),
          );
        }

        void startDrag() {
          // Lock the current rendered height on drag start so dragging any
          // horizontal edge keeps height intact while compressing the image.
          final measuredH = currentHeight ?? _measureCurrentHeight();
          setState(() {
            _dragging = true;
            _dragLeft = currentLeft;
            _dragTop = currentTop;
            _dragWidth = currentWidth;
            _dragHeight = measuredH;
          });
        }

        void dragRightEdge(double dx) {
          // Left, top, and bottom edges stay completely fixed.
          final nextWidth = ((_dragWidth ?? currentWidth) + dx)
              .clamp(minWidth, maxWidth - currentLeft);
          setState(() {
            _dragLeft = currentLeft;
            _dragWidth = nextWidth;
          });
        }

        void dragLeftEdge(double dx) {
          // Right, top, and bottom edges stay completely fixed.
          final rightEdge = currentLeft + currentWidth;
          final nextLeft =
              (currentLeft + dx).clamp(0.0, rightEdge - minWidth);
          setState(() {
            _dragLeft = nextLeft;
            _dragWidth = rightEdge - nextLeft;
          });
        }

        void dragBottomEdge(double dy) {
          // Top, left, and right edges stay completely fixed.
          final baseH = _dragHeight ?? _measureCurrentHeight() ?? 200.0;
          setState(() {
            _dragTop = currentTop;
            _dragHeight = (baseH + dy).clamp(minHeight, maxHeight);
          });
        }

        void dragTopEdge(double dy) {
          // Bottom, left, and right edges stay completely fixed.
          final baseH = _dragHeight ?? _measureCurrentHeight() ?? 200.0;
          final baseT = _dragTop ?? currentTop;
          final bottomEdge = baseT + baseH;
          final rawNewTop = baseT + dy;
          if (rawNewTop >= 0) {
            final clampedTop = rawNewTop.clamp(0.0, bottomEdge - minHeight);
            setState(() {
              _dragTop = clampedTop;
              _dragHeight = bottomEdge - clampedTop;
            });
          } else {
            // Already at top=0 and dragging upward: expand height upward.
            setState(() {
              _dragTop = 0.0;
              _dragHeight = (baseH - dy).clamp(minHeight, maxHeight);
            });
          }
        }

        Widget verticalPill() => AnimatedOpacity(
              opacity: showHandles ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 120),
              child: Container(
                width: 5,
                height: 40,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.85),
                    width: 1,
                  ),
                ),
              ),
            );

        Widget horizontalPill() => AnimatedOpacity(
              opacity: showHandles ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 120),
              child: Container(
                width: 40,
                height: 5,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.85),
                    width: 1,
                  ),
                ),
              ),
            );

        return MouseRegion(
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: Container(
            margin: const EdgeInsets.symmetric(vertical: 10),
            alignment: Alignment.centerLeft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (currentTop > 0)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _dragging ? null : widget.onConvertTopGapToLine,
                    child: SizedBox(
                      width: maxWidth,
                      height: currentTop,
                    ),
                  ),
                Padding(
                  padding: EdgeInsets.only(left: currentLeft),
                  child: SizedBox(
                key: _imageBoxKey,
                width: currentWidth,
                height: currentHeight,
                child: Stack(
                  fit: currentHeight != null
                      ? StackFit.expand
                      : StackFit.passthrough,
                  alignment: Alignment.center,
                  children: [
                    GestureDetector(
                      onTap: () {
                        if (Platform.isAndroid || Platform.isIOS) {
                          setState(() => _showControls = !_showControls);
                        } else {
                          _openLightbox(context, file, item.name);
                        }
                      },
                      onDoubleTap: () =>
                          _openLightbox(context, file, item.name),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.file(
                          file,
                          // Fill exact box dimensions so compressing any edge
                          // keeps the entire image visible without cropping.
                          fit: currentHeight != null
                              ? BoxFit.fill
                              : BoxFit.contain,
                          width: currentWidth,
                          height: currentHeight,
                          errorBuilder: (_, _, _) => Container(
                            height: 120,
                            color: colors.calloutBg,
                            alignment: Alignment.center,
                            child: const Text('Unable to decode image'),
                          ),
                        ),
                      ),
                    ),
                    // Left edge handle (right edge stays fixed)
                    Positioned(
                      left: 0,
                      top: 20,
                      bottom: 20,
                      width: 18,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.resizeLeftRight,
                        child: GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onHorizontalDragStart: (_) => startDrag(),
                          onHorizontalDragUpdate: (d) => dragLeftEdge(d.delta.dx),
                          onHorizontalDragEnd: (_) => commitResize(),
                          onHorizontalDragCancel: commitResize,
                          child: Center(child: verticalPill()),
                        ),
                      ),
                    ),
                    // Right edge handle (left edge stays fixed)
                    Positioned(
                      right: 0,
                      top: 20,
                      bottom: 20,
                      width: 18,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.resizeLeftRight,
                        child: GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onHorizontalDragStart: (_) => startDrag(),
                          onHorizontalDragUpdate: (d) =>
                              dragRightEdge(d.delta.dx),
                          onHorizontalDragEnd: (_) => commitResize(),
                          onHorizontalDragCancel: commitResize,
                          child: Center(child: verticalPill()),
                        ),
                      ),
                    ),
                    // Top edge handle (bottom edge anchored; width unchanged)
                    Positioned(
                      top: 0,
                      left: 20,
                      right: 20,
                      height: 18,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.resizeUpDown,
                        child: GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onVerticalDragStart: (_) => startDrag(),
                          onVerticalDragUpdate: (d) => dragTopEdge(d.delta.dy),
                          onVerticalDragEnd: (_) => commitResize(),
                          onVerticalDragCancel: commitResize,
                          child: Center(child: horizontalPill()),
                        ),
                      ),
                    ),
                    // Bottom edge handle (top edge anchored; width unchanged)
                    Positioned(
                      bottom: 0,
                      left: 20,
                      right: 20,
                      height: 18,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.resizeUpDown,
                        child: GestureDetector(
                          behavior: HitTestBehavior.translucent,
                          onVerticalDragStart: (_) => startDrag(),
                          onVerticalDragUpdate: (d) =>
                              dragBottomEdge(d.delta.dy),
                          onVerticalDragEnd: (_) => commitResize(),
                          onVerticalDragCancel: commitResize,
                          child: Center(child: horizontalPill()),
                        ),
                      ),
                    ),
                    if (_dragging)
                      Positioned(
                        bottom: 10,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            currentHeight != null
                                ? '${currentWidth.round()} × ${currentHeight.round()} px'
                                : '${currentWidth.round()} px',
                            style: NotionTheme.inter(
                              size: 11.5,
                              weight: FontWeight.w500,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    if (showHandles && !_dragging)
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
                                    _openLightbox(context, file, item.name),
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
            ),
              ],
            ),
          ),
        );
      },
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
          margin: const EdgeInsets.symmetric(vertical: 2),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          decoration: BoxDecoration(
            color: _hover ? colors.surfaceHover : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
          ),
          child: Row(
            children: [
              Icon(
                isPdfMimeType(item?.mimeType)
                    ? Icons.picture_as_pdf_outlined
                    : Icons.insert_drive_file_outlined,
                size: 16.5,
                color: colors.iconMuted,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NotionTheme.inter(
                    size: 14.5,
                    weight: FontWeight.w500,
                    color: item == null
                        ? colors.textTertiary
                        : colors.textPrimary,
                    height: 1.25,
                    decoration: item == null
                        ? TextDecoration.none
                        : TextDecoration.underline,
                  ),
                ),
              ),
              if (_hover)
                InkWell(
                  borderRadius: BorderRadius.circular(4),
                  onTap: widget.onRemove,
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: Icon(
                      Icons.close_rounded,
                      size: 15,
                      color: colors.textTertiary,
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
  final VoidCallback? onRemovedFromParent;
  final double leftMargin;

  const _NestedChildPageRow({
    required this.item,
    required this.allItems,
    required this.onTap,
    this.onRemovedFromParent,
    this.leftMargin = 30,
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
          // `leftMargin + 8px` horizontal padding aligns vertically with title & text.
          margin: EdgeInsets.only(left: widget.leftMargin, top: 1, bottom: 1),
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
                            : isPdfMimeType(item.mimeType)
                                ? Icons.picture_as_pdf_outlined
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
                      widget.onRemovedFromParent?.call();
                    } else if (action == 'sync') {
                      await triggerReEnableSync(context, ref, item);
                    } else if (action == 'delete') {
                      final deleted =
                          await triggerThreeWayDelete(context, ref, item);
                      if (deleted) {
                        widget.onRemovedFromParent?.call();
                      }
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

/// Resolves soft, lighter Notion-inspired text colors for both light & dark modes.
const List<String?> _kTextColorKeys = [
  null,
  'gray',
  'blue',
  'green',
  'amber',
  'purple',
  'red',
];

Color _resolveBlockTextColor(String? colorKey, NotionColors colors) {
  final isDark = ThemeData.estimateBrightnessForColor(colors.canvas) ==
      Brightness.dark;
  return switch (colorKey) {
    'gray' => isDark ? const Color(0xFFA3A3A0) : const Color(0xFF787774),
    'blue' => isDark ? const Color(0xFF7AB8F5) : const Color(0xFF3D7FC2),
    'green' => isDark ? const Color(0xFF6ED2A0) : const Color(0xFF3A8E6C),
    'amber' => isDark ? const Color(0xFFF2C272) : const Color(0xFFB87D2B),
    'purple' => isDark ? const Color(0xFFC09FF5) : const Color(0xFF7D5AB5),
    'red' => isDark ? const Color(0xFFF28C8C) : const Color(0xFFC45753),
    _ => colors.textPrimary,
  };
}

/// Floating Notion-style selection toolbar appearing above (desktop) or below
/// (mobile) any block with an active text selection.
class _SelectionFormatToolbar extends StatelessWidget {
  final PageBlockType activeType;
  final String? activeColor;
  final void Function(PageBlockType type) onTurnInto;
  final void Function(String? colorKey) onSelectColor;

  const _SelectionFormatToolbar({
    required this.activeType,
    required this.activeColor,
    required this.onTurnInto,
    required this.onSelectColor,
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
      (PageBlockType.numbered, '1. List'),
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
          Container(
            width: 1,
            height: 16,
            margin: const EdgeInsets.symmetric(horizontal: 6),
            color: colors.borderStrong,
          ),
          for (final key in _kTextColorKeys)
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: Tooltip(
                message: key == null
                    ? 'Default color'
                    : '${key[0].toUpperCase()}${key.substring(1)} text',
                child: GestureDetector(
                  key: Key('text_color_${key ?? 'default'}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onSelectColor(key),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Container(
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(
                        color: _resolveBlockTextColor(key, colors),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: activeColor == key
                              ? colors.accent
                              : colors.borderStrong,
                          width: activeColor == key ? 2.0 : 1.0,
                        ),
                      ),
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
