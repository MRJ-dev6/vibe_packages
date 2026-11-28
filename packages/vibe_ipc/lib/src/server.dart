import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'messages.dart';
import 'router.dart';

/// Where to put the socket for [appName]: `$XDG_RUNTIME_DIR/<appName>/<fileName>`,
/// else `/tmp/<appName>-<user>/<fileName>`. [fileName] is `ipc.sock` unless
/// you pass another. An environment variable overrides the whole path: by
/// default `<APPNAME>_IPC_SOCK` (upper case, non-letters as `_`), or the name
/// you pass as [envVar].
String defaultSocketPath(String appName,
    [Map<String, String>? env, String fileName = 'ipc.sock', String? envVar]) {
  final e = env ?? Platform.environment;
  final key = envVar ??
      '${appName.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '_')}_IPC_SOCK';
  final o = e[key];
  if (o != null && o.isNotEmpty) return o;
  final run = e['XDG_RUNTIME_DIR'];
  if (run != null && run.isNotEmpty) return '$run/$appName/$fileName';
  return '/tmp/$appName-${e['USER'] ?? 'user'}/$fileName';
}

/// Handles one validated request and returns the answer.
typedef IpcHandler = Future<IpcResponse> Function(IpcRequest request);

/// Thrown by [IpcServer.start] when a live process already owns the socket.
class IpcAlreadyRunning implements Exception {
  /// Creates the exception for [path].
  const IpcAlreadyRunning(this.path);

  /// The socket path that is in use.
  final String path;

  @override
  String toString() => 'IpcAlreadyRunning: another process listens on $path';
}

/// A one-instance local server on a Unix domain socket.
///
/// - The socket lives in a folder set to owner-only (mode 700). No network
///   port is opened.
/// - Messages are one JSON object per line. Every request is validated
///   against your [IpcSchema] before [handler] runs.
/// - A request id that was already answered gets the first answer back and
///   the handler does not run again (the last [dedupSize] ids are remembered).
/// - `ping` is answered by the server itself with [ready], so a client can
///   wait until your app has finished starting.
/// - A socket file left by a crashed process is replaced. A socket with a live
///   owner is never taken over ([IpcAlreadyRunning]).
///
/// Unix only (Linux and macOS). Windows is not supported.
class IpcServer {
  /// Creates a server for [path].
  IpcServer(this.path, this.schema, this.handler,
      {this.ready = _alwaysReady, this.dedupSize = 64});

  /// Creates a server whose actions and handlers come from [router].
  IpcServer.router(String path, IpcRouter router,
      {bool Function() ready = _alwaysReady, int dedupSize = 64})
      : this(path, router.schema, router.handle,
            ready: ready, dedupSize: dedupSize);

  /// Socket file path.
  final String path;

  /// The accepted actions.
  final IpcSchema schema;

  /// Runs a validated request.
  final IpcHandler handler;

  /// Returns true once the app can serve requests. Used for `ping`.
  final bool Function() ready;

  /// How many answered ids to remember for de-duplication.
  final int dedupSize;

  ServerSocket? _srv;
  final _seen = <String, IpcResponse>{};
  final _running = <String, Future<IpcResponse>>{};

  static bool _alwaysReady() => true;

  /// True while the server is listening.
  bool get listening => _srv != null;

  /// Starts listening. Throws [IpcAlreadyRunning] if a live process owns [path].
  Future<void> start() async {
    if (_srv != null) return;
    final dir = Directory(File(path).parent.path)..createSync(recursive: true);
    try {
      await Process.run('chmod', ['700', dir.path]);
    } catch (_) {}
    final f = File(path);
    if (f.existsSync()) {
      try {
        final s = await Socket.connect(
            InternetAddress(path, type: InternetAddressType.unix), 0,
            timeout: const Duration(milliseconds: 500));
        s.destroy();
        throw IpcAlreadyRunning(path);
      } on SocketException {
        f.deleteSync();
      }
    }
    _srv = await ServerSocket.bind(
        InternetAddress(path, type: InternetAddressType.unix), 0);
    _srv!.listen(_serve, onError: (_) {});
  }

  void _serve(Socket s) {
    final timer = Timer(const Duration(seconds: 30), s.destroy);
    var buf = '';
    s.cast<List<int>>().transform(utf8.decoder).listen(
      (chunk) async {
        buf += chunk;
        if (buf.length > 200000) return s.destroy();
        final nl = buf.indexOf('\n');
        if (nl < 0) return;
        final line = buf.substring(0, nl);
        buf = '';
        IpcResponse res;
        try {
          final req = IpcRequest.parse(jsonDecode(line), schema);
          res = req == null
              ? const IpcResponse('', false, 'bad_request')
              : await _handle(req);
        } catch (_) {
          res = const IpcResponse('', false, 'bad_request');
        }
        try {
          s.write('${jsonEncode(res.toJson())}\n');
          await s.flush();
        } catch (_) {}
        timer.cancel();
        s.destroy();
      },
      onError: (_) => s.destroy(),
      cancelOnError: true,
    );
  }

  Future<IpcResponse> _handle(IpcRequest r) {
    if (r.action == IpcRequest.ping) {
      final rd = ready();
      return Future.value(
          IpcResponse(r.id, true, rd ? 'ok' : 'not_ready', ready: rd));
    }
    final done = _seen[r.id];
    if (done != null) return Future.value(done);
    return _running.putIfAbsent(r.id, () async {
      IpcResponse res;
      try {
        res = await handler(r);
      } catch (_) {
        res = IpcResponse(r.id, false, 'failed');
      }
      _seen[r.id] = res;
      if (_seen.length > dedupSize) _seen.remove(_seen.keys.first);
      _running.remove(r.id);
      return res;
    });
  }

  /// Stops listening and removes the socket file.
  Future<void> stop() async {
    final s = _srv;
    _srv = null;
    await s?.close();
    try {
      File(path).deleteSync();
    } catch (_) {}
  }
}
