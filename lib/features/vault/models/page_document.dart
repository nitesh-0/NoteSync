import 'package:uuid/uuid.dart';

enum PageBlockType {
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
}

/// A single editable block inside a Notion-style LocalVault page.
///
/// Serializes cleanly to human-readable UTF-8 text so blobs remain directly
/// inspectable, compatible with plain notes, and cleanly exportable in Phase 7.
class PageBlock {
  final String id;
  final PageBlockType type;
  final String text;
  final bool checked;
  final String? refItemId;
  final String? refName;

  const PageBlock({
    required this.id,
    required this.type,
    this.text = '',
    this.checked = false,
    this.refItemId,
    this.refName,
  });

  factory PageBlock.create(
    PageBlockType type, {
    String? id,
    String text = '',
    bool checked = false,
    String? refItemId,
    String? refName,
  }) {
    return PageBlock(
      id: id ?? const Uuid().v4(),
      type: type,
      text: text,
      checked: checked,
      refItemId: refItemId,
      refName: refName,
    );
  }

  PageBlock copyWith({
    PageBlockType? type,
    String? text,
    bool? checked,
    String? refItemId,
    String? refName,
  }) {
    return PageBlock(
      id: id,
      type: type ?? this.type,
      text: text ?? this.text,
      checked: checked ?? this.checked,
      refItemId: refItemId ?? this.refItemId,
      refName: refName ?? this.refName,
    );
  }
}

class PageDocument {
  static final RegExp _imageEmbedPattern =
      RegExp(r'^!\[(.*?)\]\(localvault://([A-Za-z0-9\-]+)\)$');
  static final RegExp _fileEmbedPattern =
      RegExp(r'^\[(.*?)\]\(localvault://([A-Za-z0-9\-]+)\)$');
  static final RegExp _todoCheckedPattern = RegExp(r'^- \[[xX]\] (.*)$');
  static final RegExp _todoUncheckedPattern = RegExp(r'^- \[ \] (.*)$');

  /// Parses raw UTF-8 page text into editable Notion-style blocks.
  /// Always returns at least one editable block so the canvas is never dead.
  static List<PageBlock> parse(String raw) {
    if (raw.isEmpty) {
      return [PageBlock.create(PageBlockType.text)];
    }

    final normalized = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final lines = normalized.split('\n');
    final blocks = <PageBlock>[];

    for (final line in lines) {
      final imageMatch = _imageEmbedPattern.firstMatch(line);
      if (imageMatch != null) {
        blocks.add(
          PageBlock.create(
            PageBlockType.image,
            refName: imageMatch.group(1),
            refItemId: imageMatch.group(2),
          ),
        );
        continue;
      }

      final fileMatch = _fileEmbedPattern.firstMatch(line);
      if (fileMatch != null) {
        blocks.add(
          PageBlock.create(
            PageBlockType.file,
            refName: fileMatch.group(1),
            refItemId: fileMatch.group(2),
          ),
        );
        continue;
      }

      if (line == '---') {
        blocks.add(PageBlock.create(PageBlockType.divider));
        continue;
      }

      final checkedMatch = _todoCheckedPattern.firstMatch(line);
      if (checkedMatch != null) {
        blocks.add(
          PageBlock.create(
            PageBlockType.todo,
            text: checkedMatch.group(1) ?? '',
            checked: true,
          ),
        );
        continue;
      }

      final uncheckedMatch = _todoUncheckedPattern.firstMatch(line);
      if (uncheckedMatch != null) {
        blocks.add(
          PageBlock.create(
            PageBlockType.todo,
            text: uncheckedMatch.group(1) ?? '',
            checked: false,
          ),
        );
        continue;
      }

      if (line.startsWith('### ')) {
        blocks.add(
          PageBlock.create(PageBlockType.heading3, text: line.substring(4)),
        );
        continue;
      }

      if (line.startsWith('## ')) {
        blocks.add(
          PageBlock.create(PageBlockType.heading2, text: line.substring(3)),
        );
        continue;
      }

      if (line.startsWith('# ')) {
        blocks.add(
          PageBlock.create(PageBlockType.heading1, text: line.substring(2)),
        );
        continue;
      }

      if (line.startsWith('- ')) {
        blocks.add(
          PageBlock.create(PageBlockType.bullet, text: line.substring(2)),
        );
        continue;
      }

      if (line.startsWith('> ')) {
        blocks.add(
          PageBlock.create(PageBlockType.callout, text: line.substring(2)),
        );
        continue;
      }

      blocks.add(PageBlock.create(PageBlockType.text, text: line));
    }

    if (blocks.isEmpty) {
      blocks.add(PageBlock.create(PageBlockType.text));
    }
    return blocks;
  }

  /// Serializes blocks back into clean, readable UTF-8 text.
  static String serialize(List<PageBlock> blocks) {
    if (blocks.isEmpty) return '';

    final lines = <String>[];
    for (final block in blocks) {
      switch (block.type) {
        case PageBlockType.text:
          lines.add(block.text);
        case PageBlockType.heading1:
          lines.add('# ${block.text}');
        case PageBlockType.heading2:
          lines.add('## ${block.text}');
        case PageBlockType.heading3:
          lines.add('### ${block.text}');
        case PageBlockType.bullet:
          lines.add('- ${block.text}');
        case PageBlockType.todo:
          lines.add(block.checked ? '- [x] ${block.text}' : '- [ ] ${block.text}');
        case PageBlockType.callout:
          lines.add('> ${block.text}');
        case PageBlockType.divider:
          lines.add('---');
        case PageBlockType.image:
          lines.add('![${block.refName ?? 'Image'}](localvault://${block.refItemId ?? ''})');
        case PageBlockType.file:
          lines.add('[${block.refName ?? 'File'}](localvault://${block.refItemId ?? ''})');
      }
    }
    return lines.join('\n');
  }
}
