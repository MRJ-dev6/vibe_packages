/// Optional helper that decodes a file to analysis-ready samples by running
/// the `ffmpeg` program. Not available on the web. Needs ffmpeg installed.
library;

import 'dart:io';
import 'dart:typed_data';

import 'src/analyzer.dart';
import 'src/decoder.dart';

/// Decodes [path] to mono floats at [analysisSampleRate] using [ffmpeg]
/// (the executable name or full path). Returns null when ffmpeg is missing,
/// fails, or produces no audio.
Future<Float32List?> decodeWithFfmpeg(String path,
    {String ffmpeg = 'ffmpeg'}) async {
  try {
    final proc = await Process.start(ffmpeg, [
      '-v',
      'error',
      '-i',
      path,
      '-ac',
      '1',
      '-ar',
      '$analysisSampleRate',
      '-f',
      's16le',
      '-',
    ]);
    final bb = BytesBuilder(copy: false);
    proc.stderr.drain<void>();
    await for (final c in proc.stdout) {
      bb.add(c);
    }
    final code = await proc.exitCode;
    if (code != 0 || bb.length < 4) return null;
    final bytes = bb.takeBytes();
    return pcm16ToFloat(
        Int16List.view(bytes.buffer, bytes.offsetInBytes, bytes.length ~/ 2));
  } catch (_) {
    return null;
  }
}

/// An [AudioDecoder] that runs the `ffmpeg` program. Use it with
/// `TrackAnalyzer(FfmpegDecoder())`.
class FfmpegDecoder implements AudioDecoder {
  /// Creates a decoder. [ffmpeg] is the executable name or full path.
  const FfmpegDecoder({this.ffmpeg = 'ffmpeg'});

  /// The ffmpeg executable.
  final String ffmpeg;

  @override
  Future<DecodedAudio?> decode(String path) async {
    final s = await decodeWithFfmpeg(path, ffmpeg: ffmpeg);
    return s == null ? null : DecodedAudio(s);
  }
}
