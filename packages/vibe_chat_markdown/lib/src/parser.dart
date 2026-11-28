import 'dart:convert';

import 'model.dart';

final _esc = RegExp(r'\\([\\`*_{}\[\]()#+\-.!|>~])');

String _unescape(String s) => s.replaceAllMapped(_esc, (m) => m[1]!);

/// Inline spans: **bold**, __bold__, *italic*, _italic_, `code`.
/// Reads inline Markdown into spans.
List<MdSpan> parseInline(String raw) {
  final out = <MdSpan>[];
  final buf = StringBuffer();
  void flush() {
    if (buf.isNotEmpty) out.add(MdSpan(_unescape(buf.toString())));
    buf.clear();
  }

  var i = 0;
  bool wordCh(String c) => RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(c);
  while (i < raw.length) {
    final c = raw[i];
    if (c == '\\' && i + 1 < raw.length) {
      buf.write(raw.substring(i, i + 2));
      i += 2;
      continue;
    }
    if (c == '`') {
      final e = raw.indexOf('`', i + 1);
      if (e > i + 1) {
        flush();
        out.add(MdSpan(raw.substring(i + 1, e), code: true));
        i = e + 1;
        continue;
      }
    }
    if ((raw.startsWith('**', i) || raw.startsWith('__', i)) &&
        i + 2 < raw.length) {
      final m = raw.substring(i, i + 2);
      final e = raw.indexOf(m, i + 2);
      if (e > i + 2 && raw[i + 2] != ' ') {
        flush();
        for (final s in parseInline(raw.substring(i + 2, e))) {
          out.add(MdSpan(s.text, bold: true, italic: s.italic, code: s.code));
        }
        i = e + 2;
        continue;
      }
    }
    if ((c == '*' || c == '_') &&
        i + 1 < raw.length &&
        raw[i + 1] != ' ' &&
        raw[i + 1] != c) {
      final before = i == 0 ? ' ' : raw[i - 1];
      final e = raw.indexOf(c, i + 1);
      if (e > i + 1 &&
          raw[e - 1] != ' ' &&
          !(c == '_' && wordCh(before)) &&
          !(c == '_' && e + 1 < raw.length && wordCh(raw[e + 1]))) {
        flush();
        for (final s in parseInline(raw.substring(i + 1, e))) {
          out.add(MdSpan(s.text, bold: s.bold, italic: true, code: s.code));
        }
        i = e + 1;
        continue;
      }
    }
    buf.write(c);
    i++;
  }
  flush();
  return out.isEmpty ? const [MdSpan('')] : out;
}

List<String> _cells(String line) {
  var t = line.trim();
  if (t.startsWith('|')) t = t.substring(1);
  if (t.endsWith('|') && !t.endsWith(r'\|')) t = t.substring(0, t.length - 1);
  return [for (final c in t.split(RegExp(r'(?<!\\)\|'))) _unescape(c.trim())];
}

bool _isSep(String line) {
  final c = _cells(line);
  return c.length >= 2 && c.every((x) => RegExp(r'^:?-{2,}:?$').hasMatch(x));
}

/// A reply that is only JSON becomes a key/value block, never raw braces.
MdBlock? _json(String text) {
  final t = text.trim();
  if (!(t.startsWith('{') && t.endsWith('}')) &&
      !(t.startsWith('[') && t.endsWith(']'))) {
    return null;
  }
  try {
    final v = jsonDecode(t);
    final rows = <List<String>>[];
    String flat(Object? x) {
      if (x is Map) {
        return x.entries.map((e) => '${e.key}: ${flat(e.value)}').join(', ');
      }
      if (x is List) return x.map(flat).join(', ');
      return '$x';
    }

    if (v is Map) {
      v.forEach((k, x) => rows.add(['$k', flat(x)]));
    } else if (v is List) {
      for (var i = 0; i < v.length; i++) {
        rows.add(['${i + 1}', flat(v[i])]);
      }
    } else {
      return null;
    }
    return rows.isEmpty ? null : MdKeyValues(rows);
  } catch (_) {
    return null;
  }
}

/// Reads [text] into blocks. Never throws and never leaves raw markers:
/// headings, bold, italic, code, lists, pipe tables, fenced code and
/// JSON-only replies become blocks. A malformed table becomes plain lines.
List<MdBlock> parseMarkdown(String text) {
  final j = _json(text);
  if (j != null) return [j];
  final lines = text.replaceAll('\r\n', '\n').split('\n');
  final out = <MdBlock>[];
  final para = <String>[];
  void flushPara() {
    if (para.isEmpty) return;
    out.add(MdParagraph(parseInline(para.join('\n'))));
    para.clear();
  }

  var i = 0;
  while (i < lines.length) {
    final l = lines[i];
    final t = l.trim();
    if (t.isEmpty) {
      flushPara();
      i++;
      continue;
    }
    if (t.startsWith('```')) {
      flushPara();
      final buf = <String>[];
      i++;
      while (i < lines.length && !lines[i].trim().startsWith('```')) {
        buf.add(lines[i]);
        i++;
      }
      i++;
      out.add(MdCodeBlock(buf.join('\n')));
      continue;
    }
    final h = RegExp(r'^(#{1,6})\s+(.+?)\s*#*$').firstMatch(t);
    if (h != null) {
      flushPara();
      out.add(MdHeading(h[1]!.length, parseInline(h[2]!)));
      i++;
      continue;
    }
    if (t.contains('|') &&
        (t.startsWith('|') || i + 1 < lines.length && _isSep(lines[i + 1]))) {
      flushPara();
      final block = <String>[];
      while (i < lines.length && lines[i].trim().contains('|')) {
        block.add(lines[i]);
        i++;
      }
      out.addAll(_table(block));
      continue;
    }
    final b = RegExp(r'^(?:[-*•+])\s+(.+)$').firstMatch(t);
    if (b != null) {
      flushPara();
      final items = <List<MdSpan>>[];
      while (i < lines.length) {
        final m = RegExp(r'^(?:[-*•+])\s+(.+)$').firstMatch(lines[i].trim());
        if (m == null) break;
        items.add(parseInline(m[1]!));
        i++;
      }
      out.add(MdBulletList(items));
      continue;
    }
    final n = RegExp(r'^\d{1,3}[.)]\s+(.+)$').firstMatch(t);
    if (n != null) {
      flushPara();
      final items = <List<MdSpan>>[];
      while (i < lines.length) {
        final m = RegExp(r'^\d{1,3}[.)]\s+(.+)$').firstMatch(lines[i].trim());
        if (m == null) break;
        items.add(parseInline(m[1]!));
        i++;
      }
      out.add(MdNumberedList(items));
      continue;
    }
    para.add(t);
    i++;
  }
  flushPara();
  return out;
}

/// A valid table has a header, a separator line and rows with the header's
/// column count. Anything else becomes plain lines (cells joined by " - ").
List<MdBlock> _table(List<String> lines) {
  List<MdBlock> plain() => [
        for (final l in lines)
          if (!_isSep(l) && l.trim().isNotEmpty)
            MdParagraph(
                parseInline(_cells(l).where((c) => c.isNotEmpty).join(' - ')))
      ];
  if (lines.length < 2 || !_isSep(lines[1])) return plain();
  final head = _cells(lines[0]);
  if (head.length < 2 || _cells(lines[1]).length != head.length) return plain();
  final rows = <List<String>>[];
  for (final l in lines.skip(2)) {
    final c = _cells(l);
    if (c.length != head.length) return plain();
    rows.add(c);
  }
  return [MdTable(head, rows)];
}
