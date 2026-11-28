# vibe_packages

Small, focused Dart packages extracted from the VIBE music player. Each package is standalone, has its own README, tests and example, and is published separately on pub.dev.

| Package | Version | What it does |
| --- | --- | --- |
| [vibe_analysis](packages/vibe_analysis) | 0.1.0 | Pure-Dart audio analysis from PCM samples: tempo (BPM), musical key, energy, timbre and mood. Pluggable decoders. |
| [vibe_ipc](packages/vibe_ipc) | 0.1.0 | Single-instance local IPC over a Unix domain socket, with validated actions, retry-safe ids and start-if-closed. |
| [vibe_limiter](packages/vibe_limiter) | 0.1.0 | Weighted LRU cache, bounded priority job queue, and an adaptive background-worker governor with pluggable rules. |

## Work on a package

```bash
cd packages/<name>
dart pub get
dart analyze
dart test
dart pub publish --dry-run
```

## License

MIT. See [LICENSE](LICENSE).
