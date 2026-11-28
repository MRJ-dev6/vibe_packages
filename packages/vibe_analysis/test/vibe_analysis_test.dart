import 'dart:math' as math;
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vibe_analysis/ffmpeg.dart';
import 'package:vibe_analysis/vibe_analysis.dart';

/// Short decaying noise bursts at [bpm]: a plain drum-machine style click track.
Float32List clicks(double bpm, int sr, double secs) {
  final x = Float32List((sr * secs).round());
  final rnd = math.Random(3);
  final step = 60 / bpm * sr;
  for (var t = 0.0; t < x.length; t += step) {
    final s = t.round();
    for (var i = 0; i < sr * 0.03 && s + i < x.length; i++) {
      x[s + i] = (rnd.nextDouble() * 2 - 1) * math.exp(-i / (sr * 0.006));
    }
  }
  return x;
}

/// Sum of sine notes (MIDI numbers) with a few harmonics.
Float32List chord(List<int> midi, int sr, double secs, {double amp = .2}) {
  final x = Float32List((sr * secs).round());
  for (final m in midi) {
    final f = 440 * math.pow(2, (m - 69) / 12);
    for (var h = 1; h <= 3; h++) {
      for (var i = 0; i < x.length; i++) {
        x[i] += (amp / h) * math.sin(2 * math.pi * f * h * i / sr);
      }
    }
  }
  return x;
}

void main() {
  group('featuresOnly', () {
    test('same features as a full analysis; stored values are not recomputed',
        () {
      final x = clicks(120, 8000, 40);
      final full = analyzeTrack(x);
      final f = featuresOnly(x, full.analysis);
      expect(f.toJson(), full.features.toJson());
      // a stored tempo that differs from the real one is used as given
      const stored = TrackAnalysis(60, 0.5, 'C', 'major', 0.9, 0.9);
      expect(featuresOnly(x, stored).regularity, closeTo(0.9, 1e-9));
    });
    test('isolate version and other sample rates work', () async {
      final x = clicks(120, 8000, 20);
      final a = analyzeTrack(x).analysis;
      final f = await featuresOnlyInIsolate(x, a, sampleRate: 8000);
      expect(f.toJson(), featuresOnly(x, a).toJson());
      expect(() => featuresOnly(x, a, sampleRate: 0), throwsArgumentError);
    });
  });

  group('tempo', () {
    for (final bpm in [90.0, 120.0, 140.0]) {
      test('click track at $bpm BPM', () {
        final r = analyzeTrack(clicks(bpm, 8000, 40));
        expect(r.analysis.bpm, closeTo(bpm, 2.5));
        expect(r.analysis.bpmStrength, greaterThan(.12));
      });
    }
    test('no clear beat in steady noise gives 0', () {
      final rnd = math.Random(1);
      final x = Float32List(8000 * 30);
      for (var i = 0; i < x.length; i++) {
        x[i] = (rnd.nextDouble() * 2 - 1) * .1;
      }
      expect(analyzeTrack(x).analysis.bpm, 0);
    });
  });

  group('key', () {
    test('C major triad', () {
      final a = analyzeTrack(chord([60, 64, 67], 8000, 20)).analysis;
      expect(a.key, 'C');
      expect(a.mode, 'major');
      expect(a.keyLabel, 'C major');
    });
    test('A minor triad', () {
      final a = analyzeTrack(chord([57, 60, 64], 8000, 20)).analysis;
      expect(a.key, 'A');
      expect(a.mode, 'minor');
    });
    test('silence gives no key and no tempo', () {
      final a = analyzeTrack(Float32List(8000 * 20)).analysis;
      expect(a.key, '');
      expect(a.bpm, 0);
      expect(a.energy, 0);
    });
  });

  group('energy', () {
    test('louder is higher and stays in 0..1', () {
      final q = analyzeTrack(chord([60], 8000, 10, amp: .01)).analysis.energy;
      final l = analyzeTrack(chord([60], 8000, 10, amp: .3)).analysis.energy;
      expect(l, greaterThan(q));
      expect(q, inInclusiveRange(0, 1));
      expect(l, inInclusiveRange(0, 1));
    });
  });

  group('input handling', () {
    test('other sample rates are resampled to the same answer', () {
      final a = analyzeTrack(chord([60, 64, 67], 8000, 20)).analysis;
      final b = analyzeTrack(chord([60, 64, 67], 44100, 20), sampleRate: 44100)
          .analysis;
      expect(b.key, a.key);
      expect(b.mode, a.mode);
    });
    test('bad sample rate throws', () {
      expect(() => analyzeTrack(Float32List(10), sampleRate: 0),
          throwsArgumentError);
    });
    test('very short input does not throw', () {
      final r = analyzeTrack(Float32List(100));
      expect(r.analysis.bpm, 0);
      expect(r.analysis.key, '');
    });
    test('pcm16ToFloat and toMono', () {
      final f = pcm16ToFloat(Int16List.fromList([0, 16384, -32768]));
      expect(f[1], closeTo(.5, 1e-6));
      expect(f[2], -1.0);
      final m = toMono(Float32List.fromList([1, 0, 0, 1]), 2);
      expect(m.toList(), [.5, .5]);
    });
  });

  group('features and json', () {
    test('features are in range and mood is a known word', () {
      final f = analyzeTrack(clicks(120, 8000, 30)).features;
      for (final v in [
        f.centroid,
        f.rolloff,
        f.flatness,
        f.dynamics,
        f.onsetDensity,
        f.regularity,
        f.valence,
        f.arousal
      ]) {
        expect(v, inInclusiveRange(0, 1));
      }
      expect(['upbeat', 'intense', 'relaxed', 'melancholic'], contains(f.mood));
      expect(f.timbre.length, 12);
    });
    test('similarity: a track matches itself best', () {
      final a = analyzeTrack(clicks(120, 8000, 30)).features;
      final b = analyzeTrack(chord([60, 64, 67], 8000, 30)).features;
      expect(featureSimilarity(a, a), greaterThan(featureSimilarity(a, b)));
    });
    test('TrackAnalysis json round trip', () {
      const a = TrackAnalysis(120, .5, 'C', 'major', .4, .8);
      final b = TrackAnalysis.fromJson(a.toJson());
      expect(b.bpm, 120);
      expect(b.keyLabel, 'C major');
    });
    test('TrackFeatures json round trip', () {
      final f = analyzeTrack(clicks(120, 8000, 30)).features;
      final g = TrackFeatures.fromJson(f.toJson())!;
      expect(g.mood, f.mood);
      expect(g.timbre.length, f.timbre.length);
    });
  });

  group('isolate and ffmpeg', () {
    test('isolate result equals the direct result', () async {
      final x = clicks(120, 8000, 30);
      final a = analyzeTrack(x).analysis;
      final b = (await analyzeTrackInIsolate(x)).analysis;
      expect(b.bpm, a.bpm);
      expect(b.key, a.key);
    });
    test('missing ffmpeg gives null, not a crash', () async {
      expect(
          await decodeWithFfmpeg('/nonexistent.mp3',
              ffmpeg: '/nonexistent/ffmpeg'),
          isNull);
    });
  });

  group('pluggable decoder', () {
    test('TrackAnalyzer works with a custom decoder', () async {
      final sr = analysisSampleRate;
      final clicks = Float32List(sr * 12);
      for (var i = 0; i < clicks.length; i += sr ~/ 2) {
        for (var j = 0; j < 200 && i + j < clicks.length; j++) {
          clicks[i + j] = 0.9;
        }
      }
      final r = await TrackAnalyzer(_FakeDecoder(DecodedAudio(clicks)))
          .analyzeFile('x');
      expect(r, isNotNull);
      expect(r!.analysis.bpm, greaterThan(0));
      final sync = await TrackAnalyzer(_FakeDecoder(DecodedAudio(clicks)),
              inIsolate: false)
          .analyzeFile('x');
      expect(sync!.analysis.bpm, r.analysis.bpm);
    });
    test('a decoder that fails or returns nothing gives null', () async {
      expect(await TrackAnalyzer(_FakeDecoder(null)).analyzeFile('x'), isNull);
      expect(
          await TrackAnalyzer(_FakeDecoder(DecodedAudio(Float32List(0))))
              .analyzeFile('x'),
          isNull);
      expect(
          await TrackAnalyzer(
                  const FfmpegDecoder(ffmpeg: '/nonexistent/ffmpeg'))
              .analyzeFile('x'),
          isNull);
    });
  });
}

class _FakeDecoder implements AudioDecoder {
  _FakeDecoder(this.audio);
  final DecodedAudio? audio;
  @override
  Future<DecodedAudio?> decode(String path) async => audio;
}
