import 'dart:math' as math;
import 'dart:typed_data';

import 'features.dart';
import 'track_analysis.dart';

const int kSr = 8000; // analysis sample rate
const int kFrame = 512; // onset STFT frame
const int kHop = 128; // onset STFT hop
const double kFps = kSr / kHop; // 62.5 envelope frames/sec
const int _maxWin = 75 * kSr; // analyze at most 75s

/* ---------- radix-2 FFT (in place) ---------- */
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
      var curre = 1.0, curim = 0.0;
      for (var jj = 0; jj < half; jj++) {
        final k2 = i + jj + half;
        final vre = re[k2] * curre - im[k2] * curim;
        final vim = re[k2] * curim + im[k2] * curre;
        re[k2] = re[i + jj] - vre;
        im[k2] = im[i + jj] - vim;
        re[i + jj] += vre;
        im[i + jj] += vim;
        final nre = curre * wre - curim * wim;
        curim = curre * wim + curim * wre;
        curre = nre;
      }
    }
  }
}

Float32List _hann(int n) {
  final w = Float32List(n);
  for (var i = 0; i < n; i++) {
    w[i] = 0.5 * (1 - math.cos(2 * math.pi * i / (n - 1)));
  }
  return w;
}

/* ---------- onset envelope: spectral flux + local-mean removal ---------- */
Float32List _onsetEnv(Float32List x) {
  const fl = kFrame, hop = kHop;
  final nf = ((x.length - fl) / hop).floor() + 1;
  if (nf < 8) return Float32List(0);
  final win = _hann(fl);
  final re = Float32List(fl), im = Float32List(fl);
  final prev = Float32List(fl ~/ 2);
  final env = Float32List(nf);
  for (var f = 0; f < nf; f++) {
    final o = f * hop;
    for (var i = 0; i < fl; i++) {
      re[i] = x[o + i] * win[i];
      im[i] = 0;
    }
    _fft(re, im);
    var flux = 0.0;
    for (var i = 1; i < fl ~/ 2; i++) {
      final m = math.sqrt(re[i] * re[i] + im[i] * im[i]);
      final d = m - prev[i];
      if (d > 0) flux += d;
      prev[i] = m;
    }
    env[f] = flux;
  }
  // adaptive threshold: subtract a +/-0.25s moving average, keep positive
  final w = (kFps * 0.25).round();
  final ps = Float64List(nf + 1);
  for (var i = 0; i < nf; i++) {
    ps[i + 1] = ps[i] + env[i];
  }
  final out = Float32List(nf);
  for (var i = 0; i < nf; i++) {
    final a = math.max(0, i - w), b = math.min(nf, i + w + 1);
    final v = env[i] - (ps[b] - ps[a]) / (b - a);
    out[i] = v > 0 ? v : 0;
  }
  return out;
}

/* ---------- tempo: weighted autocorrelation of the onset envelope ---------- */
(double, double) _estimateBpm(Float32List env) {
  final n = env.length;
  if (n < kFps * 8) return (0, 0);
  var mean = 0.0;
  for (var i = 0; i < n; i++) {
    mean += env[i];
  }
  mean /= n;
  final c = Float64List(n);
  var ac0 = 0.0;
  for (var i = 0; i < n; i++) {
    c[i] = env[i] - mean;
    ac0 += c[i] * c[i];
  }
  if (ac0 <= 0) return (0, 0);
  final minLag = math.max(2, (kFps * 60 / 210).round());
  final maxLag = math.min(n - 2, (kFps * 60 / 50).floor());
  if (maxLag <= minLag) return (0, 0);
  final ac = Float64List(maxLag + 1);
  for (var lag = minLag; lag <= maxLag; lag++) {
    var s = 0.0;
    final lim = n - lag;
    for (var i = 0; i < lim; i++) {
      s += c[i] * c[i + lag];
    }
    ac[lag] = s / ac0;
  }
  // perceptual prior: gaussian on log2 tempo around 120 BPM
  var best = 0, bestScore = -1.0;
  for (var lag = minLag; lag <= maxLag; lag++) {
    final bpm = 60 * kFps / lag;
    final d = math.log(bpm / 120) / math.ln2;
    final prior = math.exp(-0.5 * (d / 0.9) * (d / 0.9));
    final score = ac[lag] * (0.25 + 0.75 * prior);
    if (score > bestScore) {
      bestScore = score;
      best = lag;
    }
  }
  final strength = ac[best];
  if (best <= minLag || best >= maxLag || strength < 0.12) {
    return (0, math.max(0, strength));
  }
  // parabolic interpolation for sub-lag precision
  final y0 = ac[best - 1], y1 = ac[best], y2 = ac[best + 1];
  final denom = y0 - 2 * y1 + y2;
  var off = denom != 0 ? 0.5 * (y0 - y2) / denom : 0.0;
  if (off > 1) off = 1;
  if (off < -1) off = -1;
  var bpmF = 60 * kFps / (best + off);
  final r = bpmF.round();
  if ((bpmF - r).abs() < 0.6) {
    bpmF = r.toDouble();
  } else {
    bpmF = (bpmF * 10).round() / 10;
  }
  return (bpmF, strength);
}

/* ---------- energy: RMS dBFS mapped to 0..1 ---------- */
double _estimateEnergy(Float32List x) {
  if (x.isEmpty) return 0;
  var s = 0.0;
  for (var i = 0; i < x.length; i++) {
    s += x[i] * x[i];
  }
  final rms = math.sqrt(s / x.length);
  final db = 20 * (math.log(rms + 1e-9) / math.ln10);
  final v = (db + 55) / 45; // -55 dBFS -> 0, -10 dBFS -> 1
  return v < 0
      ? 0
      : v > 1
          ? 1
          : v;
}

/* ---------- key: chroma + Krumhansl-Kessler correlation ---------- */
const _kMaj = [
  6.35,
  2.23,
  3.48,
  2.33,
  4.38,
  4.09,
  2.52,
  5.19,
  2.39,
  3.66,
  2.29,
  2.88
];
const _kMin = [
  6.33,
  2.68,
  3.52,
  5.38,
  2.60,
  3.53,
  2.54,
  4.75,
  3.98,
  2.69,
  3.34,
  3.17
];
const _names = [
  'C',
  'C#',
  'D',
  'D#',
  'E',
  'F',
  'F#',
  'G',
  'G#',
  'A',
  'A#',
  'B'
];

double _pearson(Float64List a, List<double> b) {
  final n = a.length;
  var ma = 0.0, mb = 0.0;
  for (var i = 0; i < n; i++) {
    ma += a[i];
    mb += b[i];
  }
  ma /= n;
  mb /= n;
  var sab = 0.0, saa = 0.0, sbb = 0.0;
  for (var i = 0; i < n; i++) {
    final da = a[i] - ma, db = b[i] - mb;
    sab += da * db;
    saa += da * da;
    sbb += db * db;
  }
  return saa > 0 && sbb > 0 ? sab / math.sqrt(saa * sbb) : 0;
}

(String, String, double) _estimateKey(Float32List x) {
  const fl = 4096, hop = 2048;
  final nf = ((x.length - fl) / hop).floor() + 1;
  if (nf < 2) return ('', '', 0);
  final win = _hann(fl);
  final re = Float32List(fl), im = Float32List(fl);
  final chroma = Float64List(12);
  for (var f = 0; f < nf; f++) {
    final o = f * hop;
    for (var i = 0; i < fl; i++) {
      re[i] = x[o + i] * win[i];
      im[i] = 0;
    }
    _fft(re, im);
    for (var i = 1; i < fl ~/ 2; i++) {
      final fr = i * kSr / fl;
      if (fr < 55 || fr > 3900) continue;
      final pc =
          ((69 + 12 * math.log(fr / 440) / math.ln2).round() % 12 + 12) % 12;
      chroma[pc] += re[i] * re[i] + im[i] * im[i];
    }
  }
  var tot = 0.0;
  for (var i = 0; i < 12; i++) {
    tot += chroma[i];
  }
  if (tot <= 0) return ('', '', 0);
  var bestCorr = -2.0, bestRoot = 0;
  var bestMode = 'major';
  for (var root = 0; root < 12; root++) {
    final maj = Float64List(12), min = Float64List(12);
    for (var i = 0; i < 12; i++) {
      maj[i] = _kMaj[(i - root + 12) % 12];
      min[i] = _kMin[(i - root + 12) % 12];
    }
    final cj = _pearson(chroma, maj), cn = _pearson(chroma, min);
    if (cj > bestCorr) {
      bestCorr = cj;
      bestRoot = root;
      bestMode = 'major';
    }
    if (cn > bestCorr) {
      bestCorr = cn;
      bestRoot = root;
      bestMode = 'minor';
    }
  }
  if (bestCorr < 0.55) return ('', '', math.max(0, bestCorr));
  return (_names[bestRoot], bestMode, bestCorr);
}

/// Whole-track entry point: bounded 75s middle window (analysis.js
/// analyzeSamples).
TrackAnalysis analyzeSamples(Float32List x) => analyzeFull(x).$1;

/// bpm/energy/key AND the v2 features from ONE pass over the samples (the
/// onset envelope is computed once and shared). Pure: safe to run on a
/// background isolate.
(TrackAnalysis, TrackFeatures) analyzeFull(Float32List x) {
  var w = x;
  if (x.length > _maxWin) {
    final mid = ((x.length - _maxWin) / 2).floor();
    w = Float32List.fromList(x.sublist(mid, mid + _maxWin));
  }
  final env = _onsetEnv(w);
  final (bpm, strength) = _estimateBpm(env);
  final (key, mode, conf) = _estimateKey(w);
  double r3(double v) => (v * 1000).round() / 1000;
  final en = r3(_estimateEnergy(w));
  final ana = TrackAnalysis(bpm, en, key, mode, r3(strength), r3(conf));
  return (ana, featuresFor(w, env, ana));
}

/// Features for an already-analysed block (used when only the v2 part is
/// missing, e.g. a track analysed before the upgrade).
TrackFeatures featuresFor(Float32List w, Float32List env, TrackAnalysis a) =>
    extractFeatures(w,
        onsetEnv: env,
        envFps: kFps,
        bpm: a.bpm,
        bpmStrength: a.bpmStrength,
        energy: a.energy,
        mode: a.mode,
        keyConf: a.keyConf);

/// Feature-only pass for tracks that already have an 'ana1' entry (reuses the
/// stored bpm/energy/key so existing results never change).
TrackFeatures featuresOnly(Float32List x, TrackAnalysis a) {
  var w = x;
  if (x.length > _maxWin) {
    final mid = ((x.length - _maxWin) / 2).floor();
    w = Float32List.fromList(x.sublist(mid, mid + _maxWin));
  }
  return featuresFor(w, _onsetEnv(w), a);
}
