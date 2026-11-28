import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:test/test.dart';
import 'package:vibe_large_file_downloader/vibe_large_file_downloader.dart';

void main() {
  late HttpServer server;
  late Directory dir;
  late Uint8List data;
  var supportRange = true;
  var html = false;
  var lie = 0; // added to the HEAD length
  var cutAt = -1; // close the connection after this many bytes
  var gets = 0;
  late String url;

  FetchSpec spec({String? digest, int? bytes}) => FetchSpec(
      url: url,
      bytes: bytes ?? data.length,
      digest: digest ?? sha256.convert(data).toString());

  setUp(() async {
    data = Uint8List.fromList(
        List.generate(200000, (i) => (i * 7 + i ~/ 256) & 255));
    supportRange = true;
    html = false;
    lie = 0;
    cutAt = -1;
    gets = 0;
    dir = Directory.systemTemp.createTempSync('vf');
    server = await HttpServer.bind('127.0.0.1', 0);
    url = 'http://127.0.0.1:${server.port}/f.bin';
    server.listen((req) async {
      final res = req.response;
      if (req.method == 'HEAD') {
        res.headers.contentLength = data.length + lie;
        await res.close();
        return;
      }
      gets++;
      if (html) {
        res.headers.contentType = ContentType.html;
        res.write('<html>sign in</html>');
        await res.close();
        return;
      }
      var start = 0;
      final range = req.headers.value('range');
      if (supportRange && range != null) {
        start = int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)!.group(1)!);
        res.statusCode = 206;
      }
      var body = data.sublist(start);
      res.headers.contentLength = body.length;
      if (cutAt >= 0) {
        res.add(body.sublist(0, cutAt));
        await res.flush();
        try {
          await res.close();
        } catch (_) {}
        return;
      }
      for (var i = 0; i < body.length; i += 20000) {
        res.add(
            body.sublist(i, i + 20000 > body.length ? body.length : i + 20000));
        await res.flush();
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await res.close();
    });
  });
  tearDown(() async {
    await server.close(force: true);
    dir.deleteSync(recursive: true);
  });

  test('downloads, verifies, reports progress, leaves no .part', () async {
    final d = Downloader();
    var last = 0;
    final r = await d.download(spec(), '${dir.path}/a/f.bin',
        onProgress: (g, t) => last = g);
    expect(r.verified, true);
    expect(r.file.lengthSync(), data.length);
    expect(last, data.length);
    expect(File('${dir.path}/a/f.bin.part').existsSync(), false);
    expect(r.digest, sha256.convert(data).toString());
  });

  test('resumes a partial file with a Range request', () async {
    final dest = '${dir.path}/f.bin';
    File('$dest.part').writeAsBytesSync(data.sublist(0, 50000));
    final r = await Downloader().download(spec(), dest);
    expect(r.verified, true);
    expect(File(dest).readAsBytesSync(), data);
  });

  test('restarts from zero when the host ignores Range', () async {
    supportRange = false;
    final dest = '${dir.path}/f.bin';
    File('$dest.part').writeAsBytesSync(data.sublist(0, 50000));
    await Downloader().download(spec(), dest);
    expect(File(dest).readAsBytesSync(), data);
  });

  test('a wrong checksum fails and deletes the partial file', () async {
    final dest = '${dir.path}/f.bin';
    await expectLater(
      Downloader().download(spec(digest: 'a' * 64), dest),
      throwsA(
          isA<FetchError>().having((e) => e.code, 'code', FetchErrorCode.hash)),
    );
    expect(File(dest).existsSync(), false);
    expect(File('$dest.part').existsSync(), false);
  });

  test('wrong size is refused before downloading (HEAD) and after (no HEAD)',
      () async {
    lie = 5;
    await expectLater(
      Downloader().download(spec(), '${dir.path}/f.bin'),
      throwsA(
          isA<FetchError>().having((e) => e.code, 'code', FetchErrorCode.size)),
    );
    expect(gets, 0);
    lie = 0;
    await expectLater(
      Downloader().download(spec(bytes: data.length - 1), '${dir.path}/g.bin',
          checkHead: false),
      throwsA(
          isA<FetchError>().having((e) => e.code, 'code', FetchErrorCode.size)),
    );
  });

  test('an HTML answer is rejected as notAFile', () async {
    html = true;
    await expectLater(
      Downloader().download(spec(), '${dir.path}/f.bin', checkHead: false),
      throwsA(isA<FetchError>()
          .having((e) => e.code, 'code', FetchErrorCode.notAFile)),
    );
  });

  test('cancel keeps the partial file, then a new call resumes', () async {
    final dest = '${dir.path}/f.bin';
    final c = FetchCancel();
    await expectLater(
      Downloader()
          .download(spec(), dest, cancel: c, onProgress: (g, t) => c.cancel()),
      throwsA(isA<FetchError>()
          .having((e) => e.code, 'code', FetchErrorCode.cancelled)),
    );
    expect(File('$dest.part').existsSync(), true);
    final r = await Downloader().download(spec(), dest);
    expect(File(dest).readAsBytesSync(), data);
    expect(r.verified, true);
  });

  test('a dropped connection leaves a partial file that resumes later',
      () async {
    final dest = '${dir.path}/f.bin';
    cutAt = 30000;
    await expectLater(Downloader().download(spec(), dest), throwsA(anything));
    final have = File('$dest.part').lengthSync();
    expect(have, greaterThan(0));
    expect(have, lessThan(data.length));
    cutAt = -1;
    await Downloader().download(spec(), dest);
    expect(File(dest).readAsBytesSync(), data);
  });

  test('no expected checksum: returns unverified with the computed one',
      () async {
    final r = await Downloader()
        .download(FetchSpec(url: url, bytes: data.length), '${dir.path}/f.bin');
    expect(r.verified, false);
    expect(r.digest, sha256.convert(data).toString());
  });

  test('another algorithm can be used', () async {
    final d = Downloader(algorithm: sha1);
    final r = await d.download(
        spec(digest: sha1.convert(data).toString()), '${dir.path}/f.bin');
    expect(r.verified, true);
  });

  test('importFile verifies, copies and keeps the source', () async {
    final src = File('${dir.path}/mine.bin')..writeAsBytesSync(data);
    final r = await Downloader()
        .importFile(spec(), src.path, '${dir.path}/out/f.bin');
    expect(r.verified, true);
    expect(src.existsSync(), true);
    final bad = File('${dir.path}/bad.bin')
      ..writeAsBytesSync(data.sublist(0, 10));
    await expectLater(
      Downloader().importFile(spec(), bad.path, '${dir.path}/out/g.bin'),
      throwsA(
          isA<FetchError>().having((e) => e.code, 'code', FetchErrorCode.size)),
    );
    await expectLater(
      Downloader()
          .importFile(spec(), '${dir.path}/none', '${dir.path}/out/h.bin'),
      throwsA(isA<FetchError>()
          .having((e) => e.code, 'code', FetchErrorCode.missing)),
    );
  });

  test('unreachable host is a network error', () async {
    await server.close(force: true);
    await expectLater(
      Downloader().download(spec(), '${dir.path}/f.bin'),
      throwsA(isA<FetchError>()
          .having((e) => e.code, 'code', FetchErrorCode.network)),
    );
  });

  group('probe', () {
    test('returns the status, the size and the headers', () async {
      final r = await Downloader().probe(url);
      expect(r.ok, true);
      expect(r.bytes, data.length);
      expect(r.headers['content-length'], '${data.length}');
    });
    test('sizeHeaders picks the first header that is present', () async {
      final h = await HttpServer.bind('127.0.0.1', 0);
      addTearDown(() => h.close(force: true));
      h.listen((q) async {
        q.response.headers.set('x-linked-size', '777');
        q.response.headers.set('x-linked-etag', '"abc"');
        q.response.headers.contentLength = 5;
        await q.response.close();
      });
      final u = 'http://127.0.0.1:${h.port}/x';
      final plain = await Downloader().probe(u);
      expect(plain.bytes, 5);
      final linked =
          await Downloader(sizeHeaders: ['x-linked-size', 'content-length'])
              .probe(u);
      expect(linked.bytes, 777);
      expect(linked.headers['x-linked-etag'], '"abc"');
    });
  });
}
