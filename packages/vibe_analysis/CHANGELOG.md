## 0.1.1

- `featuresOnly` and `featuresOnlyInIsolate`: timbre, rhythm and mood features for a track whose tempo, key and energy are already stored. The stored values are kept as they are.

## 0.1.0

- First release. Extracted from the VIBE music player.
- Tempo (BPM), musical key, energy, timbre, rhythm and mood estimates from mono PCM.
- Resampling and mono helpers, isolate runner, and an optional ffmpeg decoder.
- `AudioDecoder`, `DecodedAudio` and `TrackAnalyzer` for pluggable decoding, plus `FfmpegDecoder`.
