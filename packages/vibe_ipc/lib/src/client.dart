import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'messages.dart';

/// Sends one request to an [IpcServer] and waits for its answer.
class IpcClient {
  /// Creates a client for the socket at [path].
  IpcClient(this.path);

  /// Socket file path.
  final String path;

  /// Sends [request] and returns the answer. Throws [SocketException] if
  /// nothing is listening and [TimeoutException] if no answer comes in time.
  Future<IpcResponse> send(IpcRequest request,
      {Duration timeout = const Duration(seconds: 8)}) async {
    final s = await Socket.connect(
        InternetAddress(path, type: InternetAddressType.unix), 0,
        timeout: const Duration(seconds: 2));
    try {
      s.write('${jsonEncode(request.toJson())}\n');
      await s.flush();
      final line = await s
          .cast<List<int>>()
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .first
          .timeout(timeout);
      return IpcResponse.fromJson(
          Map<String, dynamic>.from(jsonDecode(line) as Map));
    } finally {
      s.destroy();
    }
  }
}

/// Steps reported while [IpcLauncher.deliver] works.
enum IpcPhase {
  /// Looking for a running server.
  connecting,

  /// Nothing was running, so the app is being started.
  starting,

  /// The app is up but not ready yet.
  waiting,

  /// Sending the request.
  sending,

  /// Finished successfully.
  done,

  /// Finished with an error.
  failed,
}

/// Result of [IpcLauncher.deliver].
class IpcOutcome {
  /// Creates an outcome.
  const IpcOutcome(this.ok, this.code, [this.text = '', this.data = const {}]);

  /// True when the server accepted and ran the request.
  final bool ok;

  /// The server's code, or `start_failed`, `start_timeout`, `ipc_timeout`.
  final String code;

  /// The server's text.
  final String text;

  /// The server's data.
  final Map<String, dynamic> data;
}

/// Delivers a request to an app, starting the app first when it is closed.
///
/// The request is kept until the app answers `ping` as ready, so a slow start
/// never loses it. After that it is sent, and sent once more with the same id
/// if the answer is lost. The server runs it at most once.
class IpcLauncher {
  /// Creates a launcher. [spawn] starts the app (it is called once) and
  /// should throw if it cannot.
  IpcLauncher(this.client, this.spawn,
      {this.startupTimeout = const Duration(seconds: 45),
      this.poll = const Duration(milliseconds: 400),
      this.ackTimeout = const Duration(seconds: 10)});

  /// The client used to talk to the app.
  final IpcClient client;

  /// Starts the app. Called at most once per [deliver].
  final Future<void> Function() spawn;

  /// How long to wait for the app to become ready.
  final Duration startupTimeout;

  /// Pause between pings while waiting.
  final Duration poll;

  /// How long to wait for the answer to the request itself.
  final Duration ackTimeout;

  var _n = 0;

  /// A new unique request id.
  String newId() => 'r${DateTime.now().microsecondsSinceEpoch}_${_n++}';

  /// Delivers [request]. [onPhase] reports progress for a UI.
  Future<IpcOutcome> deliver(IpcRequest request,
      {void Function(IpcPhase)? onPhase}) async {
    void ph(IpcPhase p) => onPhase?.call(p);
    ph(IpcPhase.connecting);
    final deadline = DateTime.now().add(startupTimeout);
    var spawned = false;
    while (true) {
      try {
        final p = await client.send(
            IpcRequest('${request.id}-p${_n++}', IpcRequest.ping),
            timeout: const Duration(seconds: 3));
        if (p.ready) break;
        ph(IpcPhase.waiting);
      } catch (_) {
        if (!spawned) {
          spawned = true;
          ph(IpcPhase.starting);
          try {
            await spawn();
          } catch (_) {
            ph(IpcPhase.failed);
            return const IpcOutcome(false, 'start_failed');
          }
        }
      }
      if (DateTime.now().isAfter(deadline)) {
        ph(IpcPhase.failed);
        return const IpcOutcome(false, 'start_timeout');
      }
      await Future<void>.delayed(poll);
    }
    ph(IpcPhase.sending);
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final res = await client.send(request, timeout: ackTimeout);
        ph(res.ok ? IpcPhase.done : IpcPhase.failed);
        return IpcOutcome(res.ok, res.code, res.text, res.data);
      } catch (_) {
        // same id again: the server runs it at most once
      }
    }
    ph(IpcPhase.failed);
    return const IpcOutcome(false, 'ipc_timeout');
  }
}
