import 'dart:io';

import 'package:test/test.dart';
import 'package:vibe_desktop_shortcut/vibe_desktop_shortcut.dart';

final spec = ShortcutSpec(
    id: 'myapp-quick',
    name: 'MyApp Quick',
    executable: '/opt/My App/myapp',
    args: ['--quick']);
final key = KeyCombo.parse('ctrl+alt+k')!;

void main() {
  late Directory home;
  setUp(() => home = Directory.systemTemp.createTempSync('vds'));
  tearDown(() => home.deleteSync(recursive: true));

  group('KeyCombo', () {
    test('parses, orders and converts', () {
      expect(key.text, 'Ctrl+Alt+K');
      expect(key.gnome, '<Control><Alt>k');
      expect(key.hypr, 'CTRL ALT, K');
      expect(key.hyprMask, 12);
      expect(KeyCombo.parse('Super+Shift+F5')!.gnome, '<Shift><Super>F5');
      expect(KeyCombo.parse('Win+space')!.gnome, '<Super>space');
      expect(KeyCombo.parse('Ctrl+Alt+K'), key);
    });
    test('refuses unusable shortcuts', () {
      for (final bad in [
        'K',
        'Ctrl',
        'Ctrl+K+J',
        'Ctrl+Enter',
        'Ctrl+F13',
        '',
        'Ctrl++',
        '+K'
      ]) {
        expect(KeyCombo.parse(bad), isNull, reason: bad);
      }
    });
  });

  group('ShortcutSpec options (0.1.1)', () {
    test('quoteExecutable quotes a plain path, args stay plain', () {
      final q = ShortcutSpec(
          id: 'a',
          name: 'A',
          executable: '/opt/x/app',
          args: ['--quick'],
          quoteExecutable: true);
      expect(q.command, '"/opt/x/app" --quick');
    });
    test('nameFor uses the per-desktop label, else name', () {
      final n = ShortcutSpec(
          id: 'a',
          name: 'A',
          executable: 'x',
          displayNames: {Desktop.gnome: 'G'});
      expect(n.nameFor(Desktop.gnome), 'G');
      expect(n.nameFor(Desktop.kde), 'A');
    });
    test('icon and labels go into the KDE launcher file; no icon, no line',
        () async {
      final d = Directory.systemTemp.createTempSync('sc');
      addTearDown(() => d.deleteSync(recursive: true));
      Future<String> write(ShortcutSpec sp) async {
        final r = ShortcutRegistrar(
            env: {'XDG_CURRENT_DESKTOP': 'KDE'},
            home: d.path,
            run: (e, a) async => const RunResult(0));
        await r.apply(sp, KeyCombo.parse('Ctrl+Alt+K')!);
        return File('${d.path}/.local/share/applications/${sp.id}.desktop')
            .readAsStringSync();
      }

      final withIcon = await write(ShortcutSpec(
          id: 'a-q',
          name: 'Plain',
          executable: 'x',
          icon: 'myapp',
          displayNames: {Desktop.kde: 'KDE label'}));
      expect(withIcon, contains('Icon=myapp\n'));
      expect(withIcon, contains('Name=KDE label\n'));
      final without =
          await write(ShortcutSpec(id: 'b-q', name: 'Plain', executable: 'x'));
      expect(without, isNot(contains('Icon=')));
    });
    test('GNOME gets its own label', () async {
      final sets = <List<String>>[];
      final r = ShortcutRegistrar(
          env: {'XDG_CURRENT_DESKTOP': 'GNOME'},
          home: '/tmp',
          run: (e, a) async {
            sets.add(a);
            return const RunResult(0, "''");
          });
      await r.apply(
          ShortcutSpec(
              id: 'a-q',
              name: 'Plain',
              executable: 'x',
              displayNames: {Desktop.gnome: 'G label'}),
          KeyCombo.parse('Ctrl+Alt+K')!);
      expect(
          sets.any((a) => a.contains('name') && a.contains('G label')), true);
    });
    test('unsafe characters in icon are refused (line break)', () {
      expect(
          () => ShortcutSpec(id: 'a', name: 'A', executable: 'x', icon: 'a\nb'),
          throwsArgumentError);
    });
  });

  group('ShortcutSpec', () {
    test('quotes the command and rejects unsafe input', () {
      expect(spec.command, '"/opt/My App/myapp" --quick');
      expect(ShortcutSpec(id: 'a', name: 'A', executable: '/usr/bin/x').command,
          '/usr/bin/x');
      expect(() => ShortcutSpec(id: 'Bad Id', name: 'x', executable: 'x'),
          throwsArgumentError);
      expect(() => ShortcutSpec(id: 'a', name: 'x\ny', executable: 'x'),
          throwsArgumentError);
      expect(() => ShortcutSpec(id: 'a', name: 'x', executable: r'x$(id)'),
          throwsArgumentError);
      expect(
          () =>
              ShortcutSpec(id: 'a', name: 'x', executable: 'x', args: ['a"b']),
          throwsArgumentError);
      expect(() => ShortcutSpec(id: 'a', name: 'x', executable: ''),
          throwsArgumentError);
    });
  });

  test('desktop detection', () {
    expect(detectDesktop({'XDG_CURRENT_DESKTOP': 'KDE'}), Desktop.kde);
    expect(
        detectDesktop({'XDG_CURRENT_DESKTOP': 'ubuntu:GNOME'}), Desktop.gnome);
    expect(
        detectDesktop({'HYPRLAND_INSTANCE_SIGNATURE': 'x'}), Desktop.hyprland);
    expect(detectDesktop({'XDG_CURRENT_DESKTOP': 'XFCE'}), Desktop.other);
    expect(detectDesktop({}), Desktop.other);
  });

  group('KDE', () {
    ShortcutRegistrar mk(List<List<String>> calls, {bool writes = true}) =>
        ShortcutRegistrar(
          env: {'XDG_CURRENT_DESKTOP': 'KDE'},
          home: home.path,
          run: (exe, args) async {
            calls.add([exe, ...args]);
            if (exe == 'kwriteconfig6' && writes) {
              File('${home.path}/.config/kglobalshortcutsrc')
                ..createSync(recursive: true)
                ..writeAsStringSync(
                    '[services][myapp-quick.desktop]\n_launch=${args.last}\n');
              return const RunResult(0);
            }
            return RunResult(writes ? 0 : 127);
          },
        );

    test('writes the launcher, sets the key and verifies by reading back',
        () async {
      final calls = <List<String>>[];
      final r = await mk(calls).apply(spec, key);
      expect(r.status, RegistrationStatus.registered);
      final d =
          File('${home.path}/.local/share/applications/myapp-quick.desktop')
              .readAsStringSync();
      expect(d, contains('Exec="/opt/My App/myapp" --quick'));
      expect(d, contains('X-KDE-Shortcuts=Ctrl+Alt+K'));
      expect(calls.single, [
        'kwriteconfig6',
        '--file',
        'kglobalshortcutsrc',
        '--group',
        'services',
        '--group',
        'myapp-quick.desktop',
        '--key',
        '_launch',
        'Ctrl+Alt+K'
      ]);
    });
    test('no kwriteconfig: the file is written but not claimed as registered',
        () async {
      final r = await mk([], writes: false).apply(spec, key);
      expect(r.status, RegistrationStatus.written);
    });
    test('a key used by another shortcut is a conflict and nothing is written',
        () async {
      File('${home.path}/.config/kglobalshortcutsrc')
        ..createSync(recursive: true)
        ..writeAsStringSync(
            '[kwin]\nShow Desktop=Ctrl+Alt+K\tNone,none,Show\n');
      final calls = <List<String>>[];
      final r = await mk(calls).apply(spec, key);
      expect(r.status, RegistrationStatus.conflict);
      expect(r.conflicts.single, contains('kwin'));
      expect(calls, isEmpty);
      expect(
          File('${home.path}/.local/share/applications/myapp-quick.desktop')
              .existsSync(),
          false);
    });
    test('verify says missing before and written after only the file exists',
        () async {
      final reg = mk([], writes: false);
      expect(await reg.verify(spec), RegistrationStatus.missing);
      await reg.apply(spec, key);
      expect(await reg.verify(spec), RegistrationStatus.written);
    });
  });

  group('GNOME', () {
    test('sets the custom keybinding and reads it back', () async {
      final store = <String, String>{'list': "['/existing/']"};
      final calls = <List<String>>[];
      final reg = ShortcutRegistrar(
        env: {'XDG_CURRENT_DESKTOP': 'GNOME'},
        home: home.path,
        run: (exe, args) async {
          calls.add(args);
          if (args.first == 'list-recursively') return const RunResult(0);
          if (args.first == 'set') {
            store[args[2]] = args[3];
            return const RunResult(0);
          }
          if (args[2] == 'custom-keybindings') {
            return RunResult(0, store['list']!);
          }
          return RunResult(0, store[args[2]] ?? '');
        },
      );
      final r = await reg.apply(spec, key);
      expect(r.status, RegistrationStatus.registered);
      final set = calls.where((c) => c.first == 'set').toList();
      expect(set[0][3], contains('/existing/'));
      expect(set[0][3], contains('custom-keybindings/myapp-quick/'));
      expect(store['command'], '"/opt/My App/myapp" --quick');
      expect(store['binding'], '<Control><Alt>k');
    });
    test('gsettings missing gives manual', () async {
      final reg = ShortcutRegistrar(
          env: {'XDG_CURRENT_DESKTOP': 'GNOME'},
          home: home.path,
          run: (e, a) async => const RunResult(127));
      expect((await reg.apply(spec, key)).status, RegistrationStatus.manual);
    });
    test('a binding used elsewhere is a conflict', () async {
      final reg = ShortcutRegistrar(
        env: {'XDG_CURRENT_DESKTOP': 'GNOME'},
        home: home.path,
        run: (e, a) async => a.first == 'list-recursively'
            ? const RunResult(0,
                "org.gnome.shell.keybindings toggle-tray ['<Control><Alt>k']\n")
            : const RunResult(0),
      );
      final r = await reg.apply(spec, key);
      expect(r.status, RegistrationStatus.conflict);
    });
  });

  group('Hyprland', () {
    test('adds a live bind, verifies it, and returns the config line',
        () async {
      var bound = false;
      final reg = ShortcutRegistrar(
        env: {'HYPRLAND_INSTANCE_SIGNATURE': 'x'},
        home: home.path,
        run: (exe, args) async {
          if (args.first == 'keyword') {
            bound = true;
            return const RunResult(0, 'ok');
          }
          return RunResult(
              0,
              bound
                  ? '[{"modmask":99,"key":"Z","dispatcher":"exec","arg":"/opt/My App/myapp --quick"}]'
                  : '[]');
        },
      );
      final r = await reg.apply(spec, key);
      expect(r.status, RegistrationStatus.registered);
      expect(r.note, 'bind = CTRL ALT, K, exec, "/opt/My App/myapp" --quick');
    });
    test('an existing bind on the same keys is a conflict', () async {
      final reg = ShortcutRegistrar(
        env: {'HYPRLAND_INSTANCE_SIGNATURE': 'x'},
        home: home.path,
        run: (e, a) async => const RunResult(
            0, '[{"modmask":12,"key":"k","dispatcher":"exec","arg":"foo"}]'),
      );
      expect((await reg.apply(spec, key)).status, RegistrationStatus.conflict);
    });
  });

  group('other desktops and custom backends', () {
    test('an unknown desktop changes nothing and returns the command',
        () async {
      final reg = ShortcutRegistrar(
          env: {'XDG_CURRENT_DESKTOP': 'XFCE'},
          home: home.path,
          run: (e, a) async => throw StateError('must not run'));
      final r = await reg.apply(spec, key);
      expect(r.status, RegistrationStatus.manual);
      expect(r.command, '"/opt/My App/myapp" --quick');
      expect(await reg.verify(spec), RegistrationStatus.missing);
      expect(await reg.conflicts(spec, key), isEmpty);
    });
    test('a custom backend is used for its desktop', () async {
      final reg = ShortcutRegistrar(
          env: {'XDG_CURRENT_DESKTOP': 'KDE'}, backends: [_Fake()]);
      expect(
          (await reg.apply(spec, key)).status, RegistrationStatus.registered);
    });
  });
}

class _Fake implements ShortcutBackend {
  @override
  Desktop get desktop => Desktop.kde;
  @override
  Future<List<String>> conflicts(ShortcutSpec spec, KeyCombo key) async => [];
  @override
  Future<ShortcutResult> register(ShortcutSpec spec, KeyCombo key) async =>
      ShortcutResult(RegistrationStatus.registered, desktop, spec.command);
  @override
  Future<RegistrationStatus> verify(ShortcutSpec spec, [KeyCombo? key]) async =>
      RegistrationStatus.registered;
}
