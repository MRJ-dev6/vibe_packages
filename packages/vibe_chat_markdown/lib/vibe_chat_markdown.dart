/// A safe Markdown reader for chat and AI replies. It returns plain data
/// (blocks and spans), not widgets, so you can render it with Flutter, HTML,
/// or plain text. It never shows raw Markdown markers.
///
/// ```dart
/// final blocks = parseMarkdown('**Now playing**\n- Song A\n- Song B');
/// for (final b in blocks) {
///   switch (b) {
///     case MdBulletList(:final items): print(items.length);
///     default: break;
///   }
/// }
/// ```
///
/// `package:vibe_chat_markdown/bidi.dart` has helpers for mixed Arabic and
/// English text.
library;

export 'src/model.dart';
export 'src/parser.dart' show parseInline, parseMarkdown;
export 'src/plain.dart' show toPlainText;
