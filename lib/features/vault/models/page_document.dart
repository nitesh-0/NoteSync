import 'package:uuid/uuid.dart';

enum PageBlockType {
  text,
  heading1,
  heading2,
  heading3,
  bullet,
  numbered,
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
  final String? color;
  final bool checked;
  final String? refItemId;
  final String? refName;
  final double? width;
  final double? height;
  final double? leftOffset;
  final double? topOffset;

  const PageBlock({
    required this.id,
    required this.type,
    this.text = '',
    this.color,
    this.checked = false,
    this.refItemId,
    this.refName,
    this.width,
    this.height,
    this.leftOffset,
    this.topOffset,
  });

  factory PageBlock.create(
    PageBlockType type, {
    String? id,
    String text = '',
    String? color,
    bool checked = false,
    String? refItemId,
    String? refName,
    double? width,
    double? height,
    double? leftOffset,
    double? topOffset,
  }) {
    return PageBlock(
      id: id ?? const Uuid().v4(),
      type: type,
      text: text,
      color: color,
      checked: checked,
      refItemId: refItemId,
      refName: refName,
      width: width,
      height: height,
      leftOffset: leftOffset,
      topOffset: topOffset,
    );
  }

  PageBlock copyWith({
    PageBlockType? type,
    String? text,
    String? color,
    bool clearColor = false,
    bool? checked,
    String? refItemId,
    String? refName,
    double? width,
    double? height,
    double? leftOffset,
    double? topOffset,
  }) {
    return PageBlock(
      id: id,
      type: type ?? this.type,
      text: text ?? this.text,
      color: clearColor ? null : (color ?? this.color),
      checked: checked ?? this.checked,
      refItemId: refItemId ?? this.refItemId,
      refName: refName ?? this.refName,
      width: width ?? this.width,
      height: height ?? this.height,
      leftOffset: leftOffset ?? this.leftOffset,
      topOffset: topOffset ?? this.topOffset,
    );
  }
}

class PageDocument {
  static final RegExp _imageEmbedPattern = RegExp(
    r'^!\[(.*?)\]\(localvault://([A-Za-z0-9\-]+)(?:#([a-z0-9=&.\-]+))?\)$',
  );
  static final RegExp _fileEmbedPattern =
      RegExp(r'^\[(.*?)\]\(localvault://([A-Za-z0-9\-]+)\)$');
  static final RegExp _todoCheckedPattern = RegExp(r'^- \[[xX]\] (.*)$');
  static final RegExp _todoUncheckedPattern = RegExp(r'^- \[ \] (.*)$');
  static final RegExp _numberedPattern = RegExp(r'^\d+\. (.*)$');
  static final RegExp _colorSuffixPattern =
      RegExp(r'<!--c:([a-z]+)-->\s*$');

  static (String, String?) _extractColor(String rawText) {
    final match = _colorSuffixPattern.firstMatch(rawText);
    if (match == null) return (rawText, null);
    final stripped = rawText.substring(0, match.start);
    return (stripped, match.group(1));
  }

  static String _appendColor(String text, String? color) {
    if (color == null || color.isEmpty) return text;
    return '$text<!--c:$color-->';
  }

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
        final fragment = imageMatch.group(3);
        double? w;
        double? h;
        double? l;
        double? t;
        if (fragment != null && fragment.isNotEmpty) {
          for (final part in fragment.split('&')) {
            final kv = part.split('=');
            if (kv.length != 2) continue;
            final val = double.tryParse(kv[1]);
            if (val == null) continue;
            switch (kv[0]) {
              case 'w':
                w = val;
              case 'h':
                h = val;
              case 'l':
                l = val;
              case 't':
                t = val;
            }
          }
        }
        blocks.add(
          PageBlock.create(
            PageBlockType.image,
            refName: imageMatch.group(1),
            refItemId: imageMatch.group(2),
            width: w,
            height: h,
            leftOffset: l,
            topOffset: t,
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
        final (text, color) = _extractColor(checkedMatch.group(1) ?? '');
        blocks.add(
          PageBlock.create(
            PageBlockType.todo,
            text: text,
            color: color,
            checked: true,
          ),
        );
        continue;
      }

      final uncheckedMatch = _todoUncheckedPattern.firstMatch(line);
      if (uncheckedMatch != null) {
        final (text, color) = _extractColor(uncheckedMatch.group(1) ?? '');
        blocks.add(
          PageBlock.create(
            PageBlockType.todo,
            text: text,
            color: color,
            checked: false,
          ),
        );
        continue;
      }

      final numberedMatch = _numberedPattern.firstMatch(line);
      if (numberedMatch != null) {
        final (text, color) = _extractColor(numberedMatch.group(1) ?? '');
        blocks.add(
          PageBlock.create(
            PageBlockType.numbered,
            text: text,
            color: color,
          ),
        );
        continue;
      }

      if (line.startsWith('### ')) {
        final (text, color) = _extractColor(line.substring(4));
        blocks.add(
          PageBlock.create(PageBlockType.heading3, text: text, color: color),
        );
        continue;
      }

      if (line.startsWith('## ')) {
        final (text, color) = _extractColor(line.substring(3));
        blocks.add(
          PageBlock.create(PageBlockType.heading2, text: text, color: color),
        );
        continue;
      }

      if (line.startsWith('# ')) {
        final (text, color) = _extractColor(line.substring(2));
        blocks.add(
          PageBlock.create(PageBlockType.heading1, text: text, color: color),
        );
        continue;
      }

      if (line.startsWith('- ')) {
        final (text, color) = _extractColor(line.substring(2));
        blocks.add(
          PageBlock.create(PageBlockType.bullet, text: text, color: color),
        );
        continue;
      }

      if (line.startsWith('> ')) {
        final (text, color) = _extractColor(line.substring(2));
        blocks.add(
          PageBlock.create(PageBlockType.callout, text: text, color: color),
        );
        continue;
      }

      final (text, color) = _extractColor(line);
      blocks.add(PageBlock.create(PageBlockType.text, text: text, color: color));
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
    var listNumber = 0;
    for (final block in blocks) {
      if (block.type == PageBlockType.numbered) {
        listNumber++;
      } else {
        listNumber = 0;
      }
      switch (block.type) {
        case PageBlockType.text:
          lines.add(_appendColor(block.text, block.color));
        case PageBlockType.heading1:
          lines.add('# ${_appendColor(block.text, block.color)}');
        case PageBlockType.heading2:
          lines.add('## ${_appendColor(block.text, block.color)}');
        case PageBlockType.heading3:
          lines.add('### ${_appendColor(block.text, block.color)}');
        case PageBlockType.bullet:
          lines.add('- ${_appendColor(block.text, block.color)}');
        case PageBlockType.numbered:
          lines.add('$listNumber. ${_appendColor(block.text, block.color)}');
        case PageBlockType.todo:
          final prefix = block.checked ? '- [x] ' : '- [ ] ';
          lines.add('$prefix${_appendColor(block.text, block.color)}');
        case PageBlockType.callout:
          lines.add('> ${_appendColor(block.text, block.color)}');
        case PageBlockType.divider:
          lines.add('---');
        case PageBlockType.image:
          final params = <String>[
            if (block.width != null) 'w=${block.width!.round()}',
            if (block.height != null) 'h=${block.height!.round()}',
            if (block.leftOffset != null && block.leftOffset! > 0)
              'l=${block.leftOffset!.round()}',
            if (block.topOffset != null && block.topOffset! > 0)
              't=${block.topOffset!.round()}',
          ];
          final suffix = params.isEmpty ? '' : '#${params.join('&')}';
          lines.add(
            '![${block.refName ?? 'Image'}](localvault://${block.refItemId ?? ''}$suffix)',
          );
        case PageBlockType.file:
          lines.add('[${block.refName ?? 'File'}](localvault://${block.refItemId ?? ''})');
      }
    }
    return lines.join('\n');
  }
}
