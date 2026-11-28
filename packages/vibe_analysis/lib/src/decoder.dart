import 'dart:typed_data';

import 'analyzer.dart';

/// Mono audio samples ready for analysis.
class DecodedAudio {
  /// Creates decoded audio. [sampleRate] must be positive.
  const DecodedAudio(this.samples, {this.sampleRate = analysisSampleRate});

  /// Mono samples in the range -1 to 1.
  final Float32List samples;

  /// Samples per second.
  final int sampleRate;
}

/// Turns a file into [DecodedAudio]. Implement this to plug in any decoder:
/// a platform plugin, a pure Dart WAV reader, a test fake. Return null when
/// the file cannot be decoded.
abstract interface class AudioDecoder {
  /// Decodes [path], or returns null on failure.
  Future<DecodedAudio?> decode(String path);
}

/// Decodes with any [AudioDecoder], then analyzes. Keeps decoding and maths
/// separate, so either can be replaced.
class TrackAnalyzer {
  /// Creates an analyzer. With [inIsolate] (the default) the maths runs in a
  /// background isolate and a UI thread stays free.
  const TrackAnalyzer(this.decoder, {this.inIsolate = true});

  /// The decoder used by [analyzeFile].
  final AudioDecoder decoder;

  /// Whether to analyze in a background isolate.
  final bool inIsolate;

  /// Decodes and analyzes [path]. Returns null when decoding fails.
  Future<TrackReport?> analyzeFile(String path) async {
    final audio = await decoder.decode(path);
    if (audio == null || audio.samples.isEmpty) return null;
    return inIsolate
        ? analyzeTrackInIsolate(audio.samples, sampleRate: audio.sampleRate)
        : analyzeTrack(audio.samples, sampleRate: audio.sampleRate);
  }
}
