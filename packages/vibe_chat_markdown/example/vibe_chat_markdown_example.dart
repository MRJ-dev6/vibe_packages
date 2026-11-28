import 'package:vibe_chat_markdown/bidi.dart';
import 'package:vibe_chat_markdown/vibe_chat_markdown.dart';

void main() {
  const reply = '''
## Now playing
**Shape of You** by *Ed Sheeran*

- 96 BPM
- Key: C# minor

| Song | BPM |
| --- | --- |
| A | 120 |
''';

  for (final block in parseMarkdown(reply)) {
    switch (block) {
      case MdHeading(:final level, :final spans):
        print('H$level ${spans.map((s) => s.text).join()}');
      case MdParagraph(:final spans):
        print('P ${spans.map((s) => s.bold ? '[${s.text}]' : s.text).join()}');
      case MdBulletList(:final items):
        print('list of ${items.length}');
      case MdTable(:final header, :final rows):
        print('table ${header.length} x ${rows.length}');
      default:
        break;
    }
  }

  print(toPlainText(parseMarkdown(reply)));
  print(isRtl('شغّل Shape of You')); // true
  print(isolateOppositeRuns('شغّل Shape of You الآن').length);
}
