import 'model.dart';

/// Turns [blocks] into plain text with no Markdown markers: bullets as `- `,
/// numbered items as `1. `, tables as `a | b` rows, key/values as `key: value`.
/// Blocks are separated by a blank line.
String toPlainText(List<MdBlock> blocks) {
  String spans(List<MdSpan> s) => s.map((x) => x.text).join();
  String one(MdBlock b) => switch (b) {
        MdHeading(:final spans) => spans.map((x) => x.text).join(),
        MdParagraph(:final spans) => spans.map((x) => x.text).join(),
        MdBulletList(:final items) =>
          items.map((i) => '- ${spans(i)}').join('\n'),
        MdNumberedList(:final items) => [
            for (var i = 0; i < items.length; i++)
              '${i + 1}. ${spans(items[i])}'
          ].join('\n'),
        MdTable(:final header, :final rows) =>
          [header, ...rows].map((r) => r.join(' | ')).join('\n'),
        MdCodeBlock(:final code) => code,
        MdKeyValues(:final rows) =>
          rows.map((r) => '${r[0]}: ${r[1]}').join('\n'),
      };
  return blocks.map(one).join('\n\n');
}
