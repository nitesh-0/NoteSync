import 'package:material_ui/material_ui.dart';

import '../../../core/constants.dart';
import '../../../core/storage/app_database.dart';
import '../../../core/utils/file_utils.dart';

/// Prompts the user for a non-empty folder, note, or file name.
Future<String?> showNameInputDialog(
  BuildContext context, {
  required String title,
  required String label,
  String initialValue = '',
  String confirmLabel = 'Save',
}) {
  return showDialog<String>(
    context: context,
    builder: (context) => _NameInputDialog(
      title: title,
      label: label,
      initialValue: initialValue,
      confirmLabel: confirmLabel,
    ),
  );
}

class _NameInputDialog extends StatefulWidget {
  final String title;
  final String label;
  final String initialValue;
  final String confirmLabel;

  const _NameInputDialog({
    required this.title,
    required this.label,
    required this.initialValue,
    required this.confirmLabel,
  });

  @override
  State<_NameInputDialog> createState() => _NameInputDialogState();
}

class _NameInputDialogState extends State<_NameInputDialog> {
  late final TextEditingController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _controller.text.trim();
    if (value.isEmpty) {
      setState(() => _error = 'Name cannot be empty.');
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(
          labelText: widget.label,
          errorText: _error,
          border: const OutlineInputBorder(),
        ),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

///Sentinel object distinguishing "user cancelled" from "user selected root (null)".
class MoveDestination {
  final String? folderId;
  const MoveDestination(this.folderId);
}

/// Lets the user choose a destination folder (or Vault Root) for moving [item].
/// Excludes [item] itself and any descendant folders to prevent cycles.
Future<MoveDestination?> showMoveItemDialog(
  BuildContext context, {
  required VaultItem item,
  required List<VaultItem> allItems,
}) {
  final blockedIds = <String>{item.id};
  if (item.type == ItemType.folder || item.type == ItemType.note) {
    final childrenByParent = <String, List<String>>{};
    for (final row in allItems) {
      final parentId = row.parentId;
      if (parentId != null) {
        childrenByParent.putIfAbsent(parentId, () => []).add(row.id);
      }
    }
    final queue = <String>[item.id];
    while (queue.isNotEmpty) {
      final current = queue.removeAt(0);
      final kids = childrenByParent[current];
      if (kids == null) continue;
      for (final kid in kids) {
        if (blockedIds.add(kid)) queue.add(kid);
      }
    }
  }

  final containersByParent = <String?, List<VaultItem>>{};
  for (final row in allItems) {
    if (row.type != ItemType.folder && row.type != ItemType.note) continue;
    if (blockedIds.contains(row.id)) continue;
    containersByParent.putIfAbsent(row.parentId, () => []).add(row);
  }

  final entries = <({VaultItem folder, int depth})>[];
  void visit(String? parentId, int depth) {
    final kids = containersByParent[parentId];
    if (kids == null) return;
    for (final node in kids) {
      entries.add((folder: node, depth: depth));
      visit(node.id, depth + 1);
    }
  }

  visit(null, 1);

  return showDialog<MoveDestination>(
    context: context,
    builder: (context) {
      return AlertDialog(
        title: Text('Move "${displayPageTitle(item.name, isNote: item.type == ItemType.note)}"'),
        content: SizedBox(
          width: 360,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 360),
            child: ListView(
              shrinkWrap: true,
              children: [
                ListTile(
                  leading: const Icon(Icons.home_outlined),
                  title: const Text('Top level'),
                  selected: item.parentId == null,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  onTap: () =>
                      Navigator.of(context).pop(const MoveDestination(null)),
                ),
                const Divider(height: 8),
                if (entries.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      'No other pages available.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  )
                else
                  for (final entry in entries)
                    ListTile(
                      contentPadding: EdgeInsets.only(
                        left: 16.0 + (entry.depth - 1) * 18.0,
                        right: 12,
                      ),
                      leading: Icon(
                        entry.folder.type == ItemType.folder
                            ? Icons.folder_outlined
                            : Icons.article_outlined,
                      ),
                      title: Text(
                        displayPageTitle(
                          entry.folder.name,
                          isNote: entry.folder.type == ItemType.note,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                      selected: item.parentId == entry.folder.id,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      onTap: () => Navigator.of(context)
                          .pop(MoveDestination(entry.folder.id)),
                    ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
        ],
      );
    },
  );
}
