import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:vibe_ipc/vibe_ipc.dart';

Map<String, dynamic>? _needText(Map<String, dynamic> a) {
  final t = a['text'];
  if (t is! String || t.trim().isEmpty || t.length > 100) return null;
  return {'text': t.trim()};
}

final schema = IpcSchema({
  'echo': _needText,
  'stop': IpcSchema.noArgs,
});

Map<String, dynamic> msg(String action, Map<String, dynamic> args,
        {String id = 'a1', int v = 1}) =>
    {'v': v, 'id': id, 'action': action, 'args': args};

void main() {
  late Directory dir;
  late String sock;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('vipc');
    sock = '${dir.path}/app/ipc.sock';
  });
  tearDown(() => dir.deleteSync(recursive: true));

  group('request validation', () {
    test('accepts registered actions and cleans args', () {
      final r = IpcRequest.parse(
          msg('echo', {'text': '  hi  ', 'extra': 1}), schema)!;
      expect(r.action, 'echo');
      expect(r.args, {'text': 'hi'});
      expect(IpcRequest.parse(msg('ping', {}), schema)?.action, 'ping');
    });
    test('refuses unknown actions, bad ids, wrong version and bad shapes', () {
      for (final bad in [
        msg('exec', {'cmd': 'ls'}),
        msg('echo', {}),
        msg('echo', {'text': 'x' * 101}),
        msg('echo', {'text': 'ok'}, id: ''),
        msg('echo', {'text': 'ok'}, id: 'has space'),
        msg('echo', {'text': 'ok'}, id: 'x' * 65),
        msg('echo', {'text': 'ok'}, v: 2),
        {'v': 1, 'id': 'a', 'action': 5, 'args': {}},
        {'v': 1, 'id': 'a', 'action': 'echo', 'args': 'nope'},
        'string',
        null,
      ]) {
        expect(IpcRequest.parse(bad, schema), isNull, reason: '$bad');
      }
    });
  });

  group('socket path', () {
    test('env override, runtime dir, tmp fallback', () {
      expect(defaultSocketPath('my-app', {'MY_APP_IPC_SOCK': '/x/s'}), '/x/s');
      expect(defaultSocketPath('app', {'XDG_RUNTIME_DIR': '/run/user/1'}),
          '/run/user/1/app/ipc.sock');
      expect(
          defaultSocketPath('app', {'USER': 'bob'}), '/tmp/app-bob/ipc.sock');
      expect(
          defaultSocketPath(
              'app', {'XDG_RUNTIME_DIR': '/run/user/1'}, 'q.sock'),
          '/run/user/1/app/q.sock');
      expect(defaultSocketPath('app', {'USER': 'bob'}, 'q.sock'),
          '/tmp/app-bob/q.sock');
      expect(
          defaultSocketPath('app', {'X_SOCK': '/x/s', 'APP_IPC_SOCK': '/no'},
              'q.sock', 'X_SOCK'),
          '/x/s');
    });
  });

  group('server and client', () {
    test('echo round trip, ping reflects ready, folder is owner-only',
        () async {
      var ready = false;
      final s = IpcServer(
          sock,
          schema,
          (r) async => IpcResponse(r.id, true, 'ok',
              text: r.args['text'] as String, data: {'n': 1}),
          ready: () => ready);
      await s.start();
      final c = IpcClient(sock);
      expect((await c.send(const IpcRequest('p1', 'ping'))).ready, false);
      ready = true;
      expect((await c.send(const IpcRequest('p2', 'ping'))).ready, true);
      final r = await c.send(const IpcRequest('e1', 'echo', {'text': 'hello'}));
      expect(r.ok, true);
      expect(r.text, 'hello');
      expect(r.data['n'], 1);
      final mode = Directory('${dir.path}/app').statSync().mode & 511;
      expect(mode, 448); // 0700
      await s.stop();
      expect(File(sock).existsSync(), false);
    });
    test('the same id runs once; a new id runs again', () async {
      var runs = 0;
      final s = IpcServer(sock, schema, (r) async {
        runs++;
        await Future<void>.delayed(const Duration(milliseconds: 50));
        return IpcResponse(r.id, true, 'ok');
      });
      await s.start();
      final c = IpcClient(sock);
      final both = await Future.wait([
        c.send(const IpcRequest('same', 'echo', {'text': 'a'})),
        c.send(const IpcRequest('same', 'echo', {'text': 'a'})),
      ]);
      expect(both.every((x) => x.ok), true);
      await c.send(const IpcRequest('same', 'echo', {'text': 'a'}));
      expect(runs, 1);
      await c.send(const IpcRequest('other', 'echo', {'text': 'a'}));
      expect(runs, 2);
      await s.stop();
    });
    test('a throwing handler gives failed, and bad JSON gives bad_request',
        () async {
      final s = IpcServer(sock, schema, (r) async => throw StateError('boom'));
      await s.start();
      expect(
          (await IpcClient(sock)
                  .send(const IpcRequest('t1', 'echo', {'text': 'a'})))
              .code,
          'failed');
      final raw = await Socket.connect(
          InternetAddress(sock, type: InternetAddressType.unix), 0);
      raw.write('not json\n');
      final line = await raw
          .cast<List<int>>()
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .first;
      expect(jsonDecode(line)['code'], 'bad_request');
      raw.destroy();
      await s.stop();
    });
    test('does not steal a live socket, replaces a stale file', () async {
      final a =
          IpcServer(sock, schema, (r) async => IpcResponse(r.id, true, 'ok'));
      await a.start();
      final b =
          IpcServer(sock, schema, (r) async => IpcResponse(r.id, true, 'ok'));
      await expectLater(b.start(), throwsA(isA<IpcAlreadyRunning>()));
      expect(
          (await IpcClient(sock).send(const IpcRequest('x', 'ping'))).ok, true);
      await a.stop();
      Directory('${dir.path}/app').createSync(recursive: true);
      File(sock).writeAsStringSync('stale');
      final c =
          IpcServer(sock, schema, (r) async => IpcResponse(r.id, true, 'ok'));
      await c.start();
      expect(c.listening, true);
      await c.stop();
    });
  });

  group('launcher', () {
    IpcLauncher mk(Future<void> Function() spawn,
            {Duration startup = const Duration(seconds: 5),
            Duration ack = const Duration(seconds: 2)}) =>
        IpcLauncher(IpcClient(sock), spawn,
            startupTimeout: startup,
            poll: const Duration(milliseconds: 20),
            ackTimeout: ack);

    test('already running: no spawn, request delivered', () async {
      final s = IpcServer(sock, schema,
          (r) async => IpcResponse(r.id, true, 'ok', text: 'done'));
      await s.start();
      var spawned = 0;
      final l = mk(() async => spawned++);
      final o = await l.deliver(IpcRequest(l.newId(), 'echo', {'text': 'a'}));
      expect(o.ok, true);
      expect(o.text, 'done');
      expect(spawned, 0);
      await s.stop();
    });
    test('slow start: spawns once, waits for ready, then delivers', () async {
      IpcServer? s;
      var spawned = 0;
      final phases = <IpcPhase>[];
      final l = mk(() async {
        spawned++;
        Timer(const Duration(milliseconds: 150), () async {
          var ready = false;
          s = IpcServer(
              sock, schema, (r) async => IpcResponse(r.id, true, 'ok'),
              ready: () => ready);
          await s!.start();
          Timer(const Duration(milliseconds: 150), () => ready = true);
        });
      });
      final o = await l.deliver(IpcRequest(l.newId(), 'echo', {'text': 'a'}),
          onPhase: phases.add);
      expect(o.ok, true);
      expect(spawned, 1);
      expect(
          phases,
          containsAllInOrder([
            IpcPhase.connecting,
            IpcPhase.starting,
            IpcPhase.waiting,
            IpcPhase.sending,
            IpcPhase.done
          ]));
      await s?.stop();
    });
    test('spawn throws: start_failed', () async {
      final l = mk(() async => throw Exception('no'));
      expect(
          (await l.deliver(IpcRequest(l.newId(), 'echo', {'text': 'a'}))).code,
          'start_failed');
    });
    test('never becomes ready: start_timeout', () async {
      final l = mk(() async {}, startup: const Duration(milliseconds: 300));
      expect(
          (await l.deliver(IpcRequest(l.newId(), 'echo', {'text': 'a'}))).code,
          'start_timeout');
    });
    test('the server says no: its code comes back', () async {
      final s = IpcServer(
          sock, schema, (r) async => IpcResponse(r.id, false, 'nope'));
      await s.start();
      final l = mk(() async {});
      final o = await l.deliver(IpcRequest(l.newId(), 'echo', {'text': 'a'}));
      expect(o.ok, false);
      expect(o.code, 'nope');
      await s.stop();
    });
    test('answer too slow: ipc_timeout, and the action ran once', () async {
      var runs = 0;
      final s = IpcServer(sock, schema, (r) async {
        runs++;
        await Future<void>.delayed(const Duration(milliseconds: 600));
        return IpcResponse(r.id, true, 'ok');
      });
      await s.start();
      final l = mk(() async {}, ack: const Duration(milliseconds: 150));
      final o = await l.deliver(IpcRequest(l.newId(), 'echo', {'text': 'a'}));
      expect(o.code, 'ipc_timeout');
      expect(runs, 1);
      await Future<void>.delayed(const Duration(milliseconds: 700));
      await s.stop();
    });
  });

  group('IpcRouter', () {
    test('routes by action, validates, and rejects duplicates', () async {
      final router = IpcRouter()
        ..on(
            'echo',
            (r) async =>
                IpcResponse(r.id, true, 'ok', text: r.args['text'] as String),
            validate: _needText)
        ..on('stop', (r) async => IpcResponse(r.id, true, 'stopped'));
      expect(() => router.on('echo', (r) async => IpcResponse(r.id, true, 'x')),
          throwsArgumentError);
      expect(() => router.on('ping', (r) async => IpcResponse(r.id, true, 'x')),
          throwsArgumentError);
      final s = IpcServer.router(sock, router);
      await s.start();
      final c = IpcClient(sock);
      final a = await c.send(const IpcRequest('r1', 'echo', {'text': ' hi '}));
      expect(a.text, 'hi');
      expect((await c.send(const IpcRequest('r2', 'stop'))).code, 'stopped');
      expect((await c.send(const IpcRequest('r3', 'echo', {'text': ''}))).code,
          'bad_request');
      expect(
          (await c.send(const IpcRequest('r4', 'nope'))).code, 'bad_request');
      expect((await router.handle(const IpcRequest('r5', 'nope'))).ok, false);
      await s.stop();
    });
  });
}
