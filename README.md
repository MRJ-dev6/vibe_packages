# vibe_packages

Small, focused Dart packages extracted from the VIBE music player. Each package is standalone, has its own README, tests and example, and is published separately on pub.dev.

| Package | Version | What it does |
| --- | --- | --- |
| [vibe_analysis](packages/vibe_analysis) | 0.1.0 | Pure-Dart audio analysis from PCM samples: tempo (BPM), musical key, energy, timbre and mood. Pluggable decoders. |
| [vibe_ipc](packages/vibe_ipc) | 0.1.0 | Single-instance local IPC over a Unix domain socket, with validated actions, retry-safe ids and start-if-closed. |
| [vibe_limiter](packages/vibe_limiter) | 0.1.0 | Weighted LRU cache, bounded priority job queue, and an adaptive background-worker governor with pluggable rules. |
| [vibe_large_file_downloader](packages/vibe_large_file_downloader) | 0.1.0 | Downloads large files to disk in chunks, with resume, progress, cancel and size and checksum verification before the file is put in place. |
| [vibe_chat_markdown](packages/vibe_chat_markdown) | 0.1.0 | Safe Markdown reader for chat and AI replies that returns plain data blocks (no widgets), plus Arabic and English text direction helpers. |
| [vibe_desktop_shortcut](packages/vibe_desktop_shortcut) | 0.1.0 | Registers a system-wide keyboard shortcut that runs a command on KDE Plasma, GNOME and Hyprland, with conflict check and read-back verification. |

## License

MIT. See [LICENSE](LICENSE).
