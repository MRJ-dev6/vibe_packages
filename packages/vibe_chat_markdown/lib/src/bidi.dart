const _lri = '\u2066', _rli = '\u2067', _pdi = '\u2069';

bool _isAr(int r) =>
    (r >= 0x0600 && r <= 0x06FF) ||
    (r >= 0x0750 && r <= 0x077F) ||
    (r >= 0xFB50 && r <= 0xFDFF) ||
    (r >= 0xFE70 && r <= 0xFEFF);

bool _isLatin(int r) =>
    (r >= 0x41 && r <= 0x5A) ||
    (r >= 0x61 && r <= 0x7A) ||
    (r >= 0xC0 && r <= 0x24F);

/// True when the first strong letter of [s] is Arabic. A text with no
/// letters is not RTL. Only Arabic and Latin letters count as strong.
bool isRtl(String s) {
  for (final r in s.runes) {
    if (_isAr(r)) return true;
    if (_isLatin(r)) return false;
  }
  return false;
}

const _arb = r'\u0600-\u06FF\u0750-\u077F\uFB50-\uFDFF\uFE70-\uFEFF';
final _ltrRun = RegExp(
    r"[A-Za-z0-9\u00C0-\u024F][A-Za-z0-9\u00C0-\u024F .,:'’&/%()+\-]*[A-Za-z0-9\u00C0-\u024F%)]|[A-Za-z0-9\u00C0-\u024F]");
final _rtlRun = RegExp('[$_arb][$_arb \u060C]*[$_arb]|[$_arb]');

/// Wraps the runs that read the other way in Unicode isolates, so song
/// titles, numbers, times and percentages keep their order inside a sentence.
///
/// The paragraph direction comes from its first strong letter, or from
/// [rtl] when you pass it. Use it on one paragraph at a time.
String isolateOppositeRuns(String line, {bool? rtl}) {
  if (line.isEmpty) return line;
  final isR = rtl ?? isRtl(line);
  if (isR) {
    if (!_ltrRun.hasMatch(line)) return line;
    return line.replaceAllMapped(_ltrRun, (m) => '$_lri${m[0]}$_pdi');
  }
  if (!_rtlRun.hasMatch(line)) return line;
  return line.replaceAllMapped(_rtlRun, (m) => '$_rli${m[0]}$_pdi');
}

/// Removes the isolate marks again, for copying text and for tests.
String stripBidiMarks(String s) =>
    s.replaceAll(RegExp('[\u2066\u2067\u2068\u2069]'), '');
