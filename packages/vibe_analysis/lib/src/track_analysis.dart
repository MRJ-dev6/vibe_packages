/// Result of analysing one track: tempo, energy and musical key.
class TrackAnalysis {
  /// Tempo in beats per minute. 0 means no clear beat was found.
  final double bpm;

  /// Loudness mapped to 0..1 (-55 dBFS is 0, -10 dBFS is 1).
  final double energy;

  /// Tonic note name such as `C#`, or an empty string when the key was too
  /// ambiguous to report.
  final String key;

  /// `major` or `minor` (empty when [key] is empty).
  final String mode;

  /// Autocorrelation strength behind [bpm], 0..1. Low values mean a weak pulse.
  final double bpmStrength;

  /// Correlation with the winning key profile, 0..1.
  final double keyConf;

  const TrackAnalysis(this.bpm, this.energy, this.key, this.mode,
      this.bpmStrength, this.keyConf);

  /// Short label such as `A minor`, or an empty string when there is no key.
  String get keyLabel => key.isEmpty ? '' : '$key $mode';

  Map<String, dynamic> toJson() => {
        'bpm': bpm,
        'energy': energy,
        'key': key,
        'mode': mode,
        'bpmStrength': bpmStrength,
        'keyConf': keyConf,
      };

  factory TrackAnalysis.fromJson(Map<String, dynamic> j) => TrackAnalysis(
        (j['bpm'] as num).toDouble(),
        (j['energy'] as num).toDouble(),
        j['key'] as String,
        j['mode'] as String,
        (j['bpmStrength'] as num).toDouble(),
        (j['keyConf'] as num).toDouble(),
      );

  @override
  String toString() =>
      'TrackAnalysis(bpm: $bpm, energy: $energy, key: $keyLabel)';
}
