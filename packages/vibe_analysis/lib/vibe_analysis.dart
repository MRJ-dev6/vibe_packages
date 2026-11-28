/// Offline audio analysis in pure Dart: tempo (BPM), musical key, energy, and
/// timbre, rhythm and mood estimates.
///
/// Feed it mono PCM samples from any decoder. The maths is plain DSP (spectral
/// flux, autocorrelation, chroma with Krumhansl-Kessler profiles, MFCC-style
/// timbre). There is no machine learning, and "mood" is a heuristic.
///
/// ```dart
/// final report = analyzeTrack(samples, sampleRate: 44100);
/// print(report.analysis.bpm);
/// ```
library;

export 'src/analyzer.dart'
    show
        TrackReport,
        analysisSampleRate,
        analyzeTrack,
        analyzeTrackInIsolate,
        analyzeTempoKeyEnergy,
        featuresOnly,
        featuresOnlyInIsolate,
        pcm16ToFloat,
        resampleForAnalysis,
        toMono;
export 'src/decoder.dart' show AudioDecoder, DecodedAudio, TrackAnalyzer;
export 'src/features.dart' show TrackFeatures, FeatureNorm, featureSimilarity;
export 'src/track_analysis.dart' show TrackAnalysis;
