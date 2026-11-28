/// A run of text with a style. Never contains Markdown markers.
class MdSpan {
  /// Creates a span.
  const MdSpan(this.text,
      {this.bold = false, this.italic = false, this.code = false});

  /// The visible text.
  final String text;

  /// Bold.
  final bool bold;

  /// Italic.
  final bool italic;

  /// Inline code.
  final bool code;

  @override
  bool operator ==(Object other) =>
      other is MdSpan &&
      other.text == text &&
      other.bold == bold &&
      other.italic == italic &&
      other.code == code;

  @override
  int get hashCode => Object.hash(text, bold, italic, code);

  @override
  String toString() =>
      'MdSpan($text${bold ? ' bold' : ''}${italic ? ' italic' : ''}${code ? ' code' : ''})';
}

/// One block of a message. Switch over the subclasses; the compiler checks
/// that every kind is handled.
sealed class MdBlock {
  const MdBlock();
}

/// A heading. [level] is 1 to 6.
final class MdHeading extends MdBlock {
  /// Creates a heading.
  const MdHeading(this.level, this.spans);

  /// 1 to 6.
  final int level;

  /// The heading text.
  final List<MdSpan> spans;
}

/// A paragraph. Line breaks inside it are kept as `\n`.
final class MdParagraph extends MdBlock {
  /// Creates a paragraph.
  const MdParagraph(this.spans);

  /// The text.
  final List<MdSpan> spans;
}

/// A bullet list.
final class MdBulletList extends MdBlock {
  /// Creates a bullet list.
  const MdBulletList(this.items);

  /// One list of spans per item.
  final List<List<MdSpan>> items;
}

/// A numbered list. The numbers are not kept; number the items yourself.
final class MdNumberedList extends MdBlock {
  /// Creates a numbered list.
  const MdNumberedList(this.items);

  /// One list of spans per item.
  final List<List<MdSpan>> items;
}

/// A table with a header and rows of the same width.
final class MdTable extends MdBlock {
  /// Creates a table.
  const MdTable(this.header, this.rows);

  /// Column titles.
  final List<String> header;

  /// Rows, each as wide as [header].
  final List<List<String>> rows;
}

/// A fenced code block.
final class MdCodeBlock extends MdBlock {
  /// Creates a code block.
  const MdCodeBlock(this.code);

  /// The code without the fences.
  final String code;
}

/// A reply that was only JSON, shown as key and value rows instead of braces.
final class MdKeyValues extends MdBlock {
  /// Creates key/value rows.
  const MdKeyValues(this.rows);

  /// `[key, value]` pairs. List items use their 1-based number as the key.
  final List<List<String>> rows;
}
