import 'dart:isolate';
import 'dart:typed_data';

import 'analysis_core.dart' as core;
import 'features.dart';
import 'track_analysis.dart';

/// Sample rate the analysis works at. Input at another rate is resampled.
const int analysisSampleRate = core.kSr;

/// Tempo, key, energy and feature estimates for one track.
class TrackReport {
  /// Tempo, energy and key.
  final TrackAnalysis analysis;

  /// Timbre, rhythm and mood estimates. Heuristics from signal statistics,
  /// not semantic understanding.
  final TrackFeatures features;
  const TrackReport(this.analysis, this.features);
}

/// Converts signed 16-bit PCM to floats in -1..1.
Float32List pcm16ToFloat(Int16List pcm) {
  final out = Float32List(pcm.length);
  for (var i = 0; i < pcm.length; i++) {
    out[i] = pcm[i] / 32768.0;
  }
  return out;
}

/// Mixes interleaved [channels] down to mono.
Float32List toMono(Float32List samples, int channels) {
  if (channels <= 1) return samples;
  final n = samples.length ~/ channels;
  final out = Float32List(n);
  for (var i = 0; i < n; i++) {
    var s = 0.0;
    for (var c = 0; c < channels; c++) {
      s += samples[i * channels + c];
    }
    out[i] = s / channels;
  }
  return out;
}

/// Resamples mono audio to [analysisSampleRate] with a box (averaging)
/// filter. Fine for analysis; not meant for listening.
Float32List resampleForAnalysis(Float32List mono, int sampleRate) {
  if (sampleRate <= 0) throw ArgumentError.value(sampleRate, 'sampleRate');
  if (sampleRate == analysisSampleRate) return mono;
  final ratio = sampleRate / analysisSampleRate;
  final n = (mono.length / ratio).floor();
  final out = Float32List(n);
  for (var i = 0; i < n; i++) {
    final a = (i * ratio).floor();
    var b = ((i + 1) * ratio).ceil();
    if (b > mono.length) b = mono.length;
    if (b <= a) continue;
    var s = 0.0;
    for (var j = a; j < b; j++) {
      s += mono[j];
    }
    out[i] = s / (b - a);
  }
  return out;
}

/// Analyses mono [samples] (floats in -1..1) recorded at [sampleRate].
///
/// Only the middle 75 seconds are used, so cost is bounded. The call is pure
/// and synchronous: use [analyzeTrackInIsolate] to keep a UI thread free.
/// Throws [ArgumentError] when [sampleRate] is not positive.
TrackReport analyzeTrack(Float32List samples,
    {int sampleRate = analysisSampleRate}) {
  final x = resampleForAnalysis(samples, sampleRate);
  final (a, f) = core.analyzeFull(x);
  return TrackReport(a, f);
}

/// Like [analyzeTrack] but runs on a background isolate.
Future<TrackReport> analyzeTrackInIsolate(Float32List samples,
    {int sampleRate = analysisSampleRate}) {
  return Isolate.run(() => analyzeTrack(samples, sampleRate: sampleRate));
}

/// Tempo, key and energy only.
TrackAnalysis analyzeTempoKeyEnergy(Float32List samples,
    {int sampleRate = analysisSampleRate}) {
  return core.analyzeSamples(resampleForAnalysis(samples, sampleRate));
}

/// Timbre, rhythm and mood features only, for a track whose [stored] tempo,
/// key and energy are already known (for example from a cache written before
/// features existed). The stored values are used as they are, so they never
/// change. Throws [ArgumentError] when [sampleRate] is not positive.
TrackFeatures featuresOnly(Float32List samples, TrackAnalysis stored,
    {int sampleRate = analysisSampleRate}) {
  return core.featuresOnly(resampleForAnalysis(samples, sampleRate), stored);
}

/// Like [featuresOnly] but runs on a background isolate.
Future<TrackFeatures> featuresOnlyInIsolate(
    Float32List samples, TrackAnalysis stored,
    {int sampleRate = analysisSampleRate}) {
  return Isolate.run(
      () => featuresOnly(samples, stored, sampleRate: sampleRate));
}
