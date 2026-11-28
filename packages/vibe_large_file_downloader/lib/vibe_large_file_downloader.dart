/// A downloader for large files: streams to disk in chunks and resumes. The file is written as `<name>.part`,
/// resumed after interruptions, and moved into place only after its size and
/// checksum are right. Cancel, progress, an HTML-page guard and a manual
/// import fallback are included.
///
/// ```dart
/// final d = Downloader();
/// final r = await d.download(
///   FetchSpec(url: 'https://example.com/model.bin', bytes: 1234, digest: 'ab12...'),
///   '/data/model.bin',
///   onProgress: (got, total) => print('$got / $total'),
/// );
/// print(r.verified);
/// ```
library;

export 'src/fetch.dart'
    show
        Downloader,
        FetchCancel,
        FetchError,
        FetchErrorCode,
        FetchResult,
        FetchSpec,
        ProbeResult;
