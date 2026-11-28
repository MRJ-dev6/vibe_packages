import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

/// Why a download or import failed.
enum FetchErrorCode {
  /// The server could not be reached or answered with an error status.
  network,

  /// The size is not the expected size.
  size,

  /// The checksum is not the expected one. The partial file is deleted.
  hash,

  /// Cancelled through a [FetchCancel].
  cancelled,

  /// The server sent an HTML page instead of the file (a sign-in page, a
  /// quota page, a confirm form).
  notAFile,

  /// The file to import does not exist.
  missing,
}

/// A failed download or import.
class FetchError implements Exception {
  /// Creates an error.
  const FetchError(this.code, [this.detail = '']);

  /// What went wrong.
  final FetchErrorCode code;

  /// Extra text for logs.
  final String detail;

  @override
  String toString() =>
      'FetchError(${code.name}${detail.isEmpty ? '' : ' $detail'})';
}

/// Lets the caller stop a running download.
class FetchCancel {
  bool _cancelled = false;

  /// True after [cancel].
  bool get cancelled => _cancelled;

  /// Stops the download at the next chunk. The partial file is kept so a
  /// later call can resume.
  void cancel() => _cancelled = true;
}

/// What to download and what it must be.
class FetchSpec {
  /// Creates a spec. [bytes] is the exact size. [digest] is the expected
  /// lower-case hex checksum, or null when the host publishes none.
  const FetchSpec({required this.url, required this.bytes, this.digest});

  /// Direct file URL.
  final String url;

  /// Exact size in bytes.
  final int bytes;

  /// Expected hex checksum, or null (then the file is returned unverified and
  /// its computed checksum is reported).
  final String? digest;
}

/// The outcome of a finished download or import.
class FetchResult {
  /// Creates a result.
  const FetchResult(this.file, this.digest, this.verified);

  /// The finished file.
  final File file;

  /// The checksum that was computed.
  final String digest;

  /// True when it matched an expected checksum. False when none was given.
  final bool verified;
}

/// Answer of a HEAD request (the body is never downloaded).
class ProbeResult {
  /// Creates a probe result.
  const ProbeResult(this.status, this.bytes, [this.headers = const {}]);

  /// HTTP status.
  final int status;

  /// Size if the host said (see [Downloader.sizeHeaders]).
  final int? bytes;

  /// All response headers, keys in lower case. Lets the caller read extra
  /// facts such as a published checksum.
  final Map<String, String> headers;

  /// True for a 2xx status.
  bool get ok => status >= 200 && status < 300;
}

/// Downloads files safely: a `.part` file is written first, resumed with a
/// Range request after an interruption, and only moved to its final name once
/// the size and checksum are right.
///
/// The checksum algorithm is a [Hash] from `package:crypto`, SHA-256 by
/// default. Pass `sha1`, `sha512` or another [Hash] to change it.
class Downloader {
  /// Creates a downloader. Pass [client] to reuse or fake the HTTP client.
  Downloader({
    http.Client? client,
    this.algorithm = sha256,
    this.sizeHeaders = const ['content-length'],
  }) : _http = client ?? http.Client();

  /// Response headers read for the size, first one present wins. Some hosts
  /// put the real size in a special header (for example `x-linked-size`).
  final List<String> sizeHeaders;

  /// The checksum algorithm.
  final Hash algorithm;

  final http.Client _http;

  /// Closes the HTTP client.
  void close() => _http.close();

  /// HEAD request: is the URL reachable, how big is it, and what headers came
  /// back?
  Future<ProbeResult> probe(String url) async {
    final r = await _http
        .send(http.Request('HEAD', Uri.parse(url))..followRedirects = true);
    int? len;
    for (final h in sizeHeaders) {
      final v = r.headers[h.toLowerCase()];
      if (v != null) {
        len = int.tryParse(v);
        break;
      }
    }
    return ProbeResult(r.statusCode, len, r.headers);
  }

  /// Downloads [spec] to [dest].
  ///
  /// - With [checkHead] the server size is checked first, so a wrong file is
  ///   refused before any bytes are fetched. Turn it off for hosts that do
  ///   not answer HEAD correctly.
  /// - With [rejectHtml] an HTML answer throws [FetchErrorCode.notAFile].
  /// - A leftover `<dest>.part` is resumed when the server supports Range,
  ///   and restarted from zero when it does not.
  /// - [onProgress] gets bytes received and the expected total.
  Future<FetchResult> download(
    FetchSpec spec,
    String dest, {
    void Function(int got, int total)? onProgress,
    FetchCancel? cancel,
    bool checkHead = true,
    bool rejectHtml = true,
  }) async {
    File(dest).parent.createSync(recursive: true);
    if (checkHead) {
      final h = await probe(spec.url)
          .catchError((Object _) => const ProbeResult(0, null));
      if (!h.ok) throw FetchError(FetchErrorCode.network, 'head ${h.status}');
      if (h.bytes != null && h.bytes != spec.bytes) {
        throw FetchError(
            FetchErrorCode.size, 'server ${h.bytes} != ${spec.bytes}');
      }
    }
    final part = File('$dest.part');
    await _fetch(spec, part, onProgress, cancel, rejectHtml);
    return _finish(spec, part, File(dest));
  }

  /// Verifies a file the user downloaded another way and puts it at [dest].
  /// The source file is copied, never moved or changed.
  Future<FetchResult> importFile(
      FetchSpec spec, String source, String dest) async {
    final s = File(source);
    if (!s.existsSync()) throw const FetchError(FetchErrorCode.missing);
    File(dest).parent.createSync(recursive: true);
    final part = File('$dest.part');
    s.copySync(part.path);
    return _finish(spec, part, File(dest));
  }

  /// Checksum of a file as lower-case hex, using [algorithm].
  Future<String> hashFile(String path) async {
    final out = _Sink();
    final input = algorithm.startChunkedConversion(out);
    await for (final c in File(path).openRead()) {
      input.add(c);
    }
    input.close();
    return out.digest.toString();
  }

  Future<void> _fetch(
    FetchSpec spec,
    File part,
    void Function(int, int)? onProgress,
    FetchCancel? cancel,
    bool rejectHtml,
  ) async {
    var have = part.existsSync() ? part.lengthSync() : 0;
    if (have > spec.bytes) {
      part.deleteSync();
      have = 0;
    }
    if (have == spec.bytes) return;
    final req = http.Request('GET', Uri.parse(spec.url));
    if (have > 0) req.headers['Range'] = 'bytes=$have-';
    final http.StreamedResponse resp;
    try {
      resp = await _http.send(req);
    } on SocketException catch (e) {
      throw FetchError(FetchErrorCode.network, e.message);
    }
    if (rejectHtml &&
        (resp.headers['content-type'] ?? '').contains('text/html')) {
      await resp.stream.drain<void>();
      throw FetchError(
          FetchErrorCode.notAFile, 'html answer ${resp.statusCode}');
    }
    if (resp.statusCode == 200 && have > 0) {
      have = 0; // the host ignored Range: start over
      part.writeAsBytesSync(const []);
    } else if (resp.statusCode != 200 && resp.statusCode != 206) {
      await resp.stream.drain<void>();
      throw FetchError(FetchErrorCode.network, 'status ${resp.statusCode}');
    }
    final sink =
        part.openWrite(mode: have > 0 ? FileMode.append : FileMode.write);
    var got = have;
    try {
      await for (final chunk in resp.stream) {
        if (cancel?.cancelled == true) {
          throw const FetchError(FetchErrorCode.cancelled);
        }
        sink.add(chunk);
        got += chunk.length;
        onProgress?.call(got, spec.bytes);
        if (cancel?.cancelled == true && got < spec.bytes) {
          throw const FetchError(FetchErrorCode.cancelled);
        }
      }
    } finally {
      await sink.close();
    }
  }

  Future<FetchResult> _finish(FetchSpec spec, File part, File dest) async {
    final len = part.lengthSync();
    if (len != spec.bytes) {
      throw FetchError(FetchErrorCode.size, '$len != ${spec.bytes}');
    }
    final got = await hashFile(part.path);
    final want = spec.digest?.toLowerCase();
    if (want != null && got != want) {
      part.deleteSync();
      throw const FetchError(FetchErrorCode.hash, 'mismatch');
    }
    if (dest.existsSync()) dest.deleteSync();
    part.renameSync(dest.path);
    return FetchResult(dest, got, want != null);
  }
}

class _Sink implements Sink<Digest> {
  late Digest digest;
  @override
  void add(Digest d) => digest = d;
  @override
  void close() {}
}
