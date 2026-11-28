import 'dart:convert';
import 'dart:io';

import 'key_combo.dart';
import 'model.dart';

/// One way of registering a shortcut with a desktop. The package has one for
/// KDE Plasma, GNOME and Hyprland. Implement this to add another desktop and
/// pass it to [ShortcutRegistrar].
abstract interface class ShortcutBackend {
  /// The desktop this backend handles.
  Desktop get desktop;

  /// Names of other shortcuts that already use [key] (best effort).
  Future<List<String>> conflicts(ShortcutSpec spec, KeyCombo key);

  /// Registers the shortcut. Does not check conflicts.
  Future<ShortcutResult> register(ShortcutSpec spec, KeyCombo key);

  /// Reads back what the desktop has now.
  Future<RegistrationStatus> verify(ShortcutSpec spec, [KeyCombo? key]);
}

/// KDE Plasma: a `.desktop` launcher in `~/.local/share/applications` plus
/// `kwriteconfig6` or `kwriteconfig5`. The answer comes from reading
/// `kglobalshortcutsrc` back, not from the exit code, because a running
/// Plasma may not load the file until the next login.
class KdeBackend implements ShortcutBackend {
  /// Creates the backend for [home] using [run] to start programs.
  KdeBackend({required this.home, required this.run});

  /// The user's home folder.
  final String home;

  /// Runs programs.
  final RunFn run;

  @override
  Desktop get desktop => Desktop.kde;

  String _file(ShortcutSpec s) => '${s.id}.desktop';

  @override
  Future<List<String>> conflicts(ShortcutSpec spec, KeyCombo key) async {
    final out = <String>[];
    try {
      final f = File('$home/.config/kglobalshortcutsrc');
      if (!f.existsSync()) return out;
      var comp = '';
      for (final line in f.readAsLinesSync()) {
        if (line.startsWith('[')) {
          comp = line.replaceAll(RegExp(r'[\[\]]'), '');
          continue;
        }
        final i = line.indexOf('=');
        if (i < 0 || comp.contains(_file(spec))) continue;
        final keys = line.substring(i + 1).split(',').first.split('\t');
        if (keys.any((x) => KeyCombo.parse(x) == key)) {
          out.add('$comp: ${line.substring(0, i)}');
        }
      }
    } catch (_) {}
    return out;
  }

  @override
  Future<ShortcutResult> register(ShortcutSpec spec, KeyCombo key) async {
    final dir = Directory('$home/.local/share/applications')
      ..createSync(recursive: true);
    File('${dir.path}/${_file(spec)}').writeAsStringSync('[Desktop Entry]\n'
        'Type=Application\n'
        'Name=${spec.nameFor(Desktop.kde)}\n'
        'Exec=${spec.command}\n'
        '${spec.icon == null ? '' : 'Icon=${spec.icon}\n'}'
        'Terminal=false\n'
        'NoDisplay=true\n'
        'X-KDE-GlobalAccel-CommandShortcut=true\n'
        'X-KDE-Shortcuts=${key.kde}\n');
    var ok = false;
    for (final w in ['kwriteconfig6', 'kwriteconfig5']) {
      final r = await run(w, [
        '--file',
        'kglobalshortcutsrc',
        '--group',
        'services',
        '--group',
        _file(spec),
        '--key',
        '_launch',
        key.kde,
      ]);
      if (r.code == 0) {
        ok = true;
        break;
      }
    }
    if (!ok) {
      return ShortcutResult(RegistrationStatus.written, desktop, spec.command,
          note: 'kde');
    }
    return ShortcutResult(await verify(spec, key), desktop, spec.command,
        note: 'kde');
  }

  @override
  Future<RegistrationStatus> verify(ShortcutSpec spec, [KeyCombo? key]) async {
    var registered = false;
    try {
      final t = File('$home/.config/kglobalshortcutsrc').readAsStringSync();
      final i = t.indexOf('[services][${_file(spec)}]');
      if (i >= 0) {
        final end = t.indexOf('\n[', i + 1);
        final sect = t.substring(i, end < 0 ? t.length : end);
        registered = RegExp(r'^_launch=(?!none\b)[^,\s].*', multiLine: true)
            .hasMatch(sect);
      }
    } catch (_) {}
    if (registered) return RegistrationStatus.registered;
    return File('$home/.local/share/applications/${_file(spec)}').existsSync()
        ? RegistrationStatus.written
        : RegistrationStatus.missing;
  }
}

/// GNOME: a custom keybinding set through `gsettings`.
class GnomeBackend implements ShortcutBackend {
  /// Creates the backend using [run] to start programs.
  GnomeBackend({required this.run});

  /// Runs programs.
  final RunFn run;

  static const _media = 'org.gnome.settings-daemon.plugins.media-keys';

  @override
  Desktop get desktop => Desktop.gnome;

  String _path(ShortcutSpec s) =>
      '/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/${s.id}/';

  String _schema(ShortcutSpec s) => '$_media.custom-keybinding:${_path(s)}';

  @override
  Future<List<String>> conflicts(ShortcutSpec spec, KeyCombo key) async {
    final out = <String>[];
    for (final schema in [
      'org.gnome.desktop.wm.keybindings',
      _media,
      'org.gnome.shell.keybindings'
    ]) {
      final r = await run('gsettings', ['list-recursively', schema]);
      for (final l in const LineSplitter().convert(r.out)) {
        if (l.toLowerCase().contains("'${key.gnome.toLowerCase()}'") &&
            !l.contains(spec.id)) {
          out.add(l.split(' ').take(2).join(' '));
        }
      }
    }
    return out;
  }

  @override
  Future<ShortcutResult> register(ShortcutSpec spec, KeyCombo key) async {
    final cur = await run('gsettings', ['get', _media, 'custom-keybindings']);
    if (cur.code != 0) {
      return ShortcutResult(RegistrationStatus.manual, desktop, spec.command);
    }
    final have =
        RegExp(r"'([^']+)'").allMatches(cur.out).map((m) => m[1]!).toList();
    if (!have.contains(_path(spec))) have.add(_path(spec));
    final steps = [
      [
        'set',
        _media,
        'custom-keybindings',
        "[${have.map((e) => "'$e'").join(', ')}]"
      ],
      ['set', _schema(spec), 'name', spec.nameFor(Desktop.gnome)],
      ['set', _schema(spec), 'command', spec.command],
      ['set', _schema(spec), 'binding', key.gnome],
    ];
    for (final s in steps) {
      final r = await run('gsettings', s);
      if (r.code != 0) {
        return ShortcutResult(RegistrationStatus.manual, desktop, spec.command);
      }
    }
    return ShortcutResult(await verify(spec, key), desktop, spec.command);
  }

  @override
  Future<RegistrationStatus> verify(ShortcutSpec spec, [KeyCombo? key]) async {
    final r = await run('gsettings', ['get', _schema(spec), 'binding']);
    return r.code == 0 && r.out.contains(key?.gnome ?? '<')
        ? RegistrationStatus.registered
        : RegistrationStatus.missing;
  }
}

/// Hyprland: a live bind through `hyprctl keyword bind`. Hyprland forgets it
/// at the next start, so [ShortcutResult.note] holds the line to add to
/// `hyprland.conf`.
class HyprlandBackend implements ShortcutBackend {
  /// Creates the backend using [run] to start programs.
  HyprlandBackend({required this.run});

  /// Runs programs.
  final RunFn run;

  @override
  Desktop get desktop => Desktop.hyprland;

  @override
  Future<List<String>> conflicts(ShortcutSpec spec, KeyCombo key) async {
    final out = <String>[];
    final r = await run('hyprctl', ['binds', '-j']);
    try {
      for (final b in (jsonDecode(r.out) as List)) {
        if (b is Map &&
            b['modmask'] == key.hyprMask &&
            '${b['key']}'.toUpperCase() == key.key) {
          out.add('hyprland bind: ${b['dispatcher']} ${b['arg']}');
        }
      }
    } catch (_) {}
    return out;
  }

  @override
  Future<ShortcutResult> register(ShortcutSpec spec, KeyCombo key) async {
    final line = 'bind = ${key.hypr}, exec, ${spec.command}';
    final r = await run(
        'hyprctl', ['keyword', 'bind', '${key.hypr}, exec, ${spec.command}']);
    return ShortcutResult(
      r.code == 0 ? await verify(spec, key) : RegistrationStatus.manual,
      desktop,
      spec.command,
      note: line,
    );
  }

  @override
  Future<RegistrationStatus> verify(ShortcutSpec spec, [KeyCombo? key]) async {
    final r = await run('hyprctl', ['binds', '-j']);
    return r.out.contains(spec.executable)
        ? RegistrationStatus.registered
        : RegistrationStatus.missing;
  }
}
