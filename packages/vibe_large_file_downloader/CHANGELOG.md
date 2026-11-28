## 0.1.1

- `ProbeResult.headers`: all response headers of the HEAD request (lower-case keys).
- `Downloader.sizeHeaders`: which header gives the size, in order. Default is `content-length` only, as before.

## 0.1.0

- First release. Extracted from the VIBE music player's add-on downloader.
- `Downloader` with resume, size and checksum checks, cancel, progress, HTML-page guard and `importFile`.
