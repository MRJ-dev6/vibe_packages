import 'package:test/test.dart';
import 'package:vibe_chat_markdown/bidi.dart';
import 'package:vibe_chat_markdown/vibe_chat_markdown.dart';

void main() {
  group('inline', () {
    test('bold, italic, code and plain text', () {
      expect(parseInline('a **b** *c* `d` e'), [
        const MdSpan('a '),
        const MdSpan('b', bold: true),
        const MdSpan(' '),
        const MdSpan('c', italic: true),
        const MdSpan(' '),
        const MdSpan('d', code: true),
        const MdSpan(' e'),
      ]);
    });
    test('nested bold italic, underscores in words stay, escapes are cleaned',
        () {
      expect(
          parseInline('**a *b* c**').map((s) => s.bold).every((b) => b), true);
      expect(parseInline('snake_case_name').single.text, 'snake_case_name');
      expect(parseInline(r'1\. not a list \*stars\*').single.text,
          '1. not a list *stars*');
      expect(parseInline('2 * 3 * 4').single.text, '2 * 3 * 4');
    });
    test('unclosed markers stay as text; empty gives one empty span', () {
      expect(parseInline('**open').single.text, '**open');
      expect(parseInline('').single.text, '');
    });
  });

  group('blocks', () {
    test('headings, paragraphs, lists and code fences', () {
      final b = parseMarkdown(
          '# Title\n\nHello\nworld\n\n- a\n- b\n\n1. x\n2) y\n\n```\ncode here\n```');
      expect(b[0], isA<MdHeading>().having((h) => h.level, 'level', 1));
      expect(
          b[1],
          isA<MdParagraph>()
              .having((p) => p.spans.single.text, 'text', 'Hello\nworld'));
      expect(
          b[2], isA<MdBulletList>().having((l) => l.items.length, 'items', 2));
      expect(b[3],
          isA<MdNumberedList>().having((l) => l.items.length, 'items', 2));
      expect(
          b[4], isA<MdCodeBlock>().having((c) => c.code, 'code', 'code here'));
    });
    test('a valid table becomes a table', () {
      final b = parseMarkdown(
          '| Song | BPM |\n| --- | --- |\n| A | 120 |\n| B | 90 |');
      final t = b.single as MdTable;
      expect(t.header, ['Song', 'BPM']);
      expect(t.rows, [
        ['A', '120'],
        ['B', '90']
      ]);
    });
    test('a malformed table becomes plain lines, never raw pipes', () {
      final b = parseMarkdown('| a | b |\n| c |');
      expect(b.every((x) => x is MdParagraph), true);
      expect(toPlainText(b).contains('|'), false);
    });
    test('a JSON-only reply becomes key/value rows', () {
      final b = parseMarkdown('{"title": "Song", "tags": ["a", "b"]}');
      expect((b.single as MdKeyValues).rows, [
        ['title', 'Song'],
        ['tags', 'a, b']
      ]);
      expect(parseMarkdown('[1, 2]').single, isA<MdKeyValues>());
      expect(parseMarkdown('{not json}').single, isA<MdParagraph>());
    });
    test('empty text, windows line endings, and no raw markers in the output',
        () {
      expect(parseMarkdown(''), isEmpty);
      expect(parseMarkdown('a\r\n\r\nb').length, 2);
      final plain =
          toPlainText(parseMarkdown('## **Hi**\n- `x` and *y*\n1. one'));
      expect(plain, 'Hi\n\n- x and y\n\n1. one');
    });
    test('a switch over blocks is exhaustive', () {
      String name(MdBlock b) => switch (b) {
            MdHeading() => 'h',
            MdParagraph() => 'p',
            MdBulletList() => 'ul',
            MdNumberedList() => 'ol',
            MdTable() => 't',
            MdCodeBlock() => 'c',
            MdKeyValues() => 'kv',
          };
      expect(parseMarkdown('# a\n\nb').map(name), ['h', 'p']);
    });
  });

  group('bidi', () {
    test('direction comes from the first strong letter', () {
      expect(isRtl('مرحبا Hello'), true);
      expect(isRtl('Hello مرحبا'), false);
      expect(isRtl('123 !!'), false);
      expect(isRtl('١٢٣ مرحبا'), true);
    });
    test('English runs inside Arabic are isolated and can be stripped', () {
      final s = isolateOppositeRuns('شغّل أغنية Shape of You الآن 120 BPM');
      expect(s, contains('\u2066Shape of You\u2069'));
      expect(s, contains('\u2066120 BPM\u2069'));
      expect(stripBidiMarks(s), 'شغّل أغنية Shape of You الآن 120 BPM');
    });
    test('Arabic runs inside English are isolated; pure text is unchanged', () {
      final s = isolateOppositeRuns('Now playing أهلا وسهلا today');
      expect(s, contains('\u2067أهلا وسهلا\u2069'));
      expect(isolateOppositeRuns('plain english'), 'plain english');
      expect(isolateOppositeRuns('عربي فقط'), 'عربي فقط');
      expect(isolateOppositeRuns(''), '');
      expect(isolateOppositeRuns('abc', rtl: true), '\u2066abc\u2069');
    });
  });
}
