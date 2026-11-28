/// Audio Intelligence v2 features: timbre, brightness, rhythm character,
/// dynamics and a derived valence/arousal mood estimate.
///
/// Computed from the SAME 8 kHz mono decode the bpm/key/energy pass already
/// uses (no second decode), in a pure function so it can run on a background
/// isolate. Everything is an ESTIMATE from signal statistics, not semantic
/// understanding: "mood" is a heuristic mapping of tempo, mode, energy and
/// brightness onto a valence/arousal plane. Because the decode is 8 kHz,
/// spectral features describe the 0..4 kHz band only (brightness is relative
/// within that band).
library;

import 'dart:math' as math;
import 'dart:typed_data';

const int _fl = 1024; // feature STFT frame (8 kHz => 128 ms)
const int _hop = 512;
const int _nMel = 20;
const int _nCep = 13; // c0..c12; c0 (loudness) is dropped from the vector
const double _sr = 8000;

class TrackFeatures {
  /// Mean MFCC-like coefficients c1..c12 (timbre).
  final List<double> timbre;
  final double centroid; // 0..1 of 4 kHz
  final double rolloff; // 0..1 of 4 kHz (85% energy)
  final double flatness; // 0 tonal .. 1 noisy
  final double dynamics; // 0..1 loudness spread
  final double onsetDensity; // 0..1 (onsets/s / 6)
  final double regularity; // 0..1 pulse clarity (autocorr strength)
  final double valence; // 0..1 estimate
  final double arousal; // 0..1 estimate
  const TrackFeatures({
    required this.timbre,
    required this.centroid,
    required this.rolloff,
    required this.flatness,
    required this.dynamics,
    required this.onsetDensity,
    required this.regularity,
    required this.valence,
    required this.arousal,
  });

  /// Coarse mood name from the valence/arousal quadrant (estimate).
  String get mood {
    if (arousal >= 0.55) return valence >= 0.5 ? 'upbeat' : 'intense';
    return valence >= 0.5 ? 'relaxed' : 'melancholic';
  }

  Map<String, dynamic> toJson() => {
        't': timbre.map((e) => (e * 100).round() / 100).toList(),
        'c': _r3(centroid),
        'r': _r3(rolloff),
        'fl': _r3(flatness),
        'dy': _r3(dynamics),
        'od': _r3(onsetDensity),
        'rg': _r3(regularity),
        'va': _r3(valence),
        'ar': _r3(arousal),
      };

  static TrackFeatures? fromJson(Map e) {
    try {
      final t = (e['t'] as List).map((x) => (x as num).toDouble()).toList();
      if (t.length != _nCep - 1) return null;
      double g(String k) => (e[k] as num?)?.toDouble() ?? 0;
      return TrackFeatures(
        timbre: t,
        centroid: g('c'),
        rolloff: g('r'),
        flatness: g('fl'),
        dynamics: g('dy'),
        onsetDensity: g('od'),
        regularity: g('rg'),
        valence: g('va'),
        arousal: g('ar'),
      );
    } catch (_) {
      return null;
    }
  }
}

double _r3(double v) => (v * 1000).round() / 1000;
double _c01(double v) => v < 0
    ? 0
    : v > 1
        ? 1
        : v;

/// Library-wide z-score of the timbre vector so no single coefficient
/// dominates the cosine. Built lazily from whatever is cached.
class FeatureNorm {
  final List<double> mean;
  final List<double> std;
  const FeatureNorm(this.mean, this.std);
  static const identity = FeatureNorm([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
      [1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1]);

  static FeatureNorm of(Iterable<TrackFeatures> all) {
    final n = _nCep - 1;
    final m = List<double>.filled(n, 0);
    var c = 0;
    for (final f in all) {
      for (var i = 0; i < n; i++) {
        m[i] += f.timbre[i];
      }
      c++;
    }
    if (c < 3) return identity;
    for (var i = 0; i < n; i++) {
      m[i] /= c;
    }
    final s = List<double>.filled(n, 0);
    for (final f in all) {
      for (var i = 0; i < n; i++) {
        final d = f.timbre[i] - m[i];
        s[i] += d * d;
      }
    }
    for (var i = 0; i < n; i++) {
      s[i] = math.max(1e-3, math.sqrt(s[i] / c));
    }
    return FeatureNorm(m, s);
  }
}

/// 0..1 similarity between two tracks (1 = alike). Weighted blend of timbre
/// cosine (library-normalised), rhythm character, mood distance and
/// brightness/dynamics. Tempo/key stay with the existing tempoCompat /
/// keyCompat; this adds what those cannot see.
double featureSimilarity(TrackFeatures a, TrackFeatures b,
    [FeatureNorm norm = FeatureNorm.identity]) {
  var dot = 0.0, na = 0.0, nb = 0.0;
  for (var i = 0; i < a.timbre.length; i++) {
    final x = (a.timbre[i] - norm.mean[i]) / norm.std[i];
    final y = (b.timbre[i] - norm.mean[i]) / norm.std[i];
    dot += x * y;
    na += x * x;
    nb += y * y;
  }
  final cos = (na > 0 && nb > 0) ? dot / math.sqrt(na * nb) : 0.0;
  final timbre = _c01((cos + 1) / 2); // -1..1 -> 0..1
  final rhythm = 1 -
      _c01((a.onsetDensity - b.onsetDensity).abs() * 1.6 * 0.7 +
          (a.regularity - b.regularity).abs() * 0.3);
  final mood = 1 -
      _c01(math.sqrt(math.pow(a.valence - b.valence, 2) +
              math.pow(a.arousal - b.arousal, 2)) /
          0.9);
  final tone = 1 -
      _c01(((a.centroid - b.centroid).abs() * 0.5 +
              (a.rolloff - b.rolloff).abs() * 0.2 +
              (a.dynamics - b.dynamics).abs() * 0.15 +
              (a.flatness - b.flatness).abs() * 0.15) *
          2.2);
  return 0.45 * timbre + 0.2 * rhythm + 0.2 * mood + 0.15 * tone;
}

/* ---------- extraction ---------- */

void _fft(Float32List re, Float32List im) {
  final n = re.length;
  var j = 0;
  for (var i = 1; i < n; i++) {
    var bit = n >> 1;
    for (; j & bit != 0; bit >>= 1) {
      j ^= bit;
    }
    j ^= bit;
    if (i < j) {
      final tr = re[i];
      re[i] = re[j];
      re[j] = tr;
      final ti = im[i];
      im[i] = im[j];
      im[j] = ti;
    }
  }
  for (var len = 2; len <= n; len <<= 1) {
    final ang = -2 * math.pi / len;
    final wre = math.cos(ang), wim = math.sin(ang);
    final half = len >> 1;
    for (var i = 0; i < n; i += len) {
      var cr = 1.0, ci = 0.0;
      for (var k = 0; k < half; k++) {
        final k2 = i + k + half;
        final vr = re[k2] * cr - im[k2] * ci;
        final vi = re[k2] * ci + im[k2] * cr;
        re[k2] = re[i + k] - vr;
        im[k2] = im[i + k] - vi;
        re[i + k] += vr;
        im[i + k] += vi;
        final nr = cr * wre - ci * wim;
        ci = cr * wim + ci * wre;
        cr = nr;
      }
    }
  }
}

double _hz2mel(double f) => 2595 * math.log(1 + f / 700) / math.ln10;
double _mel2hz(double m) => 700 * (math.pow(10, m / 2595) - 1);

List<Float64List>? _melBank;
Float32List? _win;
List<Float64List>? _dct;

void _init() {
  if (_melBank != null) return;
  final w = Float32List(_fl);
  for (var i = 0; i < _fl; i++) {
    w[i] = 0.5 * (1 - math.cos(2 * math.pi * i / (_fl - 1)));
  }
  _win = w;
  final lo = _hz2mel(50), hi = _hz2mel(3900);
  final pts = [
    for (var i = 0; i < _nMel + 2; i++)
      _mel2hz(lo + (hi - lo) * i / (_nMel + 1))
  ];
  final bins = pts.map((f) => f * _fl / _sr).toList();
  final bank = <Float64List>[];
  for (var m = 1; m <= _nMel; m++) {
    final f = Float64List(_fl ~/ 2);
    final l = bins[m - 1], c = bins[m], r = bins[m + 1];
    for (var k = 0; k < _fl ~/ 2; k++) {
      if (k > l && k <= c) {
        f[k] = (k - l) / (c - l);
      } else if (k > c && k < r) {
        f[k] = (r - k) / (r - c);
      }
    }
    bank.add(f);
  }
  _melBank = bank;
  _dct = [
    for (var c = 0; c < _nCep; c++)
      Float64List.fromList([
        for (var m = 0; m < _nMel; m++)
          math.cos(math.pi * c * (m + 0.5) / _nMel)
      ])
  ];
}

/// Peak count per second of an onset envelope (local maxima above an
/// adaptive threshold, min 100 ms apart), normalised so 6 onsets/s = 1.
double onsetDensityOf(Float32List env, double envFps) {
  if (env.length < 8) return 0;
  var mean = 0.0;
  for (final v in env) {
    mean += v;
  }
  mean /= env.length;
  if (mean <= 0) return 0;
  final thr =
      math.max(mean * 1.6, 2.0); // absolute floor: a steady tone has no onsets
  final gap = (envFps * 0.1).round();
  var last = -gap, n = 0;
  for (var i = 1; i < env.length - 1; i++) {
    if (env[i] > thr &&
        env[i] >= env[i - 1] &&
        env[i] > env[i + 1] &&
        i - last >= gap) {
      n++;
      last = i;
    }
  }
  final secs = env.length / envFps;
  return _c01(n / secs / 6);
}

/// Spectral/dynamic features of the (already windowed) sample block, mixed
/// with the existing bpm/energy/key results into the rhythm + mood numbers.
TrackFeatures extractFeatures(
  Float32List x, {
  required Float32List onsetEnv,
  required double envFps,
  required double bpm,
  required double bpmStrength,
  required double energy,
  required String mode,
  required double keyConf,
}) {
  _init();
  final win = _win!, bank = _melBank!, dct = _dct!;
  final nf = x.length >= _fl ? ((x.length - _fl) / _hop).floor() + 1 : 0;
  final re = Float32List(_fl), im = Float32List(_fl);
  final cep = Float64List(_nCep);
  final pw = Float64List(_fl ~/ 2);
  final mel = Float64List(_nMel);
  var active = 0;
  var cent = 0.0, roll = 0.0, flat = 0.0;
  final frameDb = <double>[];
  for (var f = 0; f < nf; f++) {
    final o = f * _hop;
    var e = 0.0;
    for (var i = 0; i < _fl; i++) {
      final v = x[o + i];
      e += v * v;
      re[i] = v * win[i];
      im[i] = 0;
    }
    final rms = math.sqrt(e / _fl);
    frameDb.add(20 * math.log(rms + 1e-9) / math.ln10);
    if (rms < 1e-4) continue; // digital silence: no timbre information
    _fft(re, im);
    var tot = 0.0, wsum = 0.0;
    for (var k = 1; k < _fl ~/ 2; k++) {
      final p = re[k] * re[k] + im[k] * im[k];
      pw[k] = p;
      tot += p;
      wsum += p * k;
    }
    if (tot <= 0) continue;
    cent += (wsum / tot) * (_sr / _fl) / 4000;
    var cum = 0.0, rk = 0;
    for (var k = 1; k < _fl ~/ 2; k++) {
      cum += pw[k];
      if (cum >= 0.85 * tot) {
        rk = k;
        break;
      }
    }
    roll += rk * (_sr / _fl) / 4000;
    // flatness over 100..3900 Hz
    var lg = 0.0, ar = 0.0, cnt = 0;
    for (var k = 13; k < 500; k++) {
      lg += math.log(pw[k] + 1e-12);
      ar += pw[k];
      cnt++;
    }
    flat += ar > 0 ? math.exp(lg / cnt) / (ar / cnt) : 0;
    for (var m = 0; m < _nMel; m++) {
      var s = 0.0;
      final b = bank[m];
      for (var k = 1; k < _fl ~/ 2; k++) {
        if (b[k] != 0) s += b[k] * pw[k];
      }
      mel[m] = math.log(s + 1e-10);
    }
    for (var c = 0; c < _nCep; c++) {
      var s = 0.0;
      final d = dct[c];
      for (var m = 0; m < _nMel; m++) {
        s += mel[m] * d[m];
      }
      cep[c] += s;
    }
    active++;
  }
  final timbre = List<double>.filled(_nCep - 1, 0);
  var centroid = 0.0, rolloff = 0.0, flatness = 0.0;
  if (active > 0) {
    for (var c = 1; c < _nCep; c++) {
      timbre[c - 1] = cep[c] / active / _nMel;
    }
    centroid = _c01(cent / active);
    rolloff = _c01(roll / active);
    flatness = _c01(flat / active);
  }
  // dynamics: spread between loud and quiet frames (p90 - p10), 30 dB = 1
  var dyn = 0.0;
  if (frameDb.length > 8) {
    final s = [...frameDb]..sort();
    dyn =
        _c01((s[(s.length * 0.9).floor()] - s[(s.length * 0.1).floor()]) / 30);
  }
  final od = onsetDensityOf(onsetEnv, envFps);
  final reg = _c01(bpmStrength);

  // Mood (estimate): valence/arousal from tempo, mode, energy, brightness.
  final tempoN = bpm > 0 ? _c01((bpm - 60) / 110) : od;
  final bright = _c01((centroid - 0.08) / 0.30);
  final arousal =
      _c01(0.38 * energy + 0.24 * tempoN + 0.22 * od + 0.16 * bright);
  final modeV = mode == 'major'
      ? 1.0
      : mode == 'minor'
          ? 0.0
          : 0.5;
  final modeW = 0.5 + 0.5 * _c01(keyConf); // trust mode more when key is clear
  final valence = _c01(0.40 * (0.5 + (modeV - 0.5) * modeW) +
      0.20 * tempoN +
      0.25 * bright +
      0.15 * energy);
  return TrackFeatures(
    timbre: timbre,
    centroid: centroid,
    rolloff: rolloff,
    flatness: flatness,
    dynamics: dyn,
    onsetDensity: od,
    regularity: reg,
    valence: valence,
    arousal: arousal,
  );
}
