import 'dart:io';

/// The desktop environments that can be handled.
enum Desktop {
  /// KDE Plasma.
  kde,

  /// GNOME and its relatives (Unity, Budgie, Cinnamon).
  gnome,

  /// Hyprland.
  hyprland,

  /// Anything else. Nothing is changed; the user binds the command by hand.
  other,
}

/// Works out the desktop from environment variables.
Desktop detectDesktop(Map<String, String> env) {
  final d = (env['XDG_CURRENT_DESKTOP'] ?? '').toLowerCase();
  if (env['HYPRLAND_INSTANCE_SIGNATURE'] != null || d.contains('hyprland')) {
    return Desktop.hyprland;
  }
  if (d.contains('kde') || env['KDE_FULL_SESSION'] == 'true') {
    return Desktop.kde;
  }
  if (d.contains('gnome') ||
      d.contains('unity') ||
      d.contains('budgie') ||
      d.contains('cinnamon')) {
    return Desktop.gnome;
  }
  return Desktop.other;
}

/// What to run, and how to label it.
class ShortcutSpec {
  /// Creates a spec. [id] is a short stable name made of lower-case letters,
  /// digits and `-`. It names the files and settings that are written, so the
  /// same id always updates the same shortcut. [executable] and [args] are a
  /// fixed program and fixed arguments. Never build them from untrusted text.
  ShortcutSpec(
      {required this.id,
      required this.name,
      required this.executable,
      this.args = const [],
      this.icon,
      this.displayNames = const {},
      this.quoteExecutable = false}) {
    if (!RegExp(r'^[a-z0-9][a-z0-9-]{0,63}$').hasMatch(id)) {
      throw ArgumentError.value(
          id, 'id', 'use lower-case letters, digits and -');
    }
    for (final s in [
      name,
      executable,
      ...args,
      ...displayNames.values,
      if (icon != null) icon!
    ]) {
      if (s.contains('\n') || s.contains('\r') || s.contains('\u0000')) {
        throw ArgumentError('line breaks and NUL are not allowed');
      }
    }
    for (final s in [executable, ...args]) {
      if (RegExp(r'[\\"$`]').hasMatch(s)) {
        throw ArgumentError.value(s, 'executable/args',
            'backslash, quote, \$ and backtick are not allowed');
      }
    }
    if (executable.isEmpty) {
      throw ArgumentError.value(executable, 'executable', 'must not be empty');
    }
  }

  /// Stable name for files and settings.
  final String id;

  /// Label shown in the desktop's settings.
  final String name;

  /// Labels that replace [name] on a given desktop, for apps whose KDE and
  /// GNOME entries are worded differently.
  final Map<Desktop, String> displayNames;

  /// The label to use on [desktop]: its entry in [displayNames], else [name].
  String nameFor(Desktop desktop) => displayNames[desktop] ?? name;

  /// Icon name or path for the KDE launcher file (`Icon=` line). Left out when
  /// null.
  final String? icon;

  /// Always put [executable] in double quotes, even when it is a plain word.
  final bool quoteExecutable;

  /// Program to run.
  final String executable;

  /// Arguments for it.
  final List<String> args;

  /// The command line, quoted so a space or `$` in a path is safe.
  String get command => [
        quoteExecutable
            ? quoteArg(executable, always: true)
            : quoteArg(executable),
        ...args.map(quoteArg),
      ].join(' ');
}

/// Wraps [s] in double quotes unless it is a plain word (or always, with
/// [always]). [ShortcutSpec]
/// already refuses characters that would need escaping.
String quoteArg(String s, {bool always = false}) {
  if (!always && RegExp(r'^[A-Za-z0-9_@%+=:,./-]+$').hasMatch(s)) return s;
  return '"${s.replaceAllMapped(RegExp(r'[\\"$`]'), (m) => '\\${m[0]}')}"';
}

/// Exit code and output of a program that was run.
class RunResult {
  /// Creates a result.
  const RunResult(this.code, [this.out = '']);

  /// Exit code. 127 means it could not be started.
  final int code;

  /// Standard output.
  final String out;
}

/// Runs a fixed program. Replace it in tests.
typedef RunFn = Future<RunResult> Function(String exe, List<String> args);

/// Runs a program with a 6 second limit. Returns code 127 when it cannot
/// start or times out.
Future<RunResult> runProcess(String exe, List<String> args) async {
  try {
    final r = await Process.run(exe, args).timeout(const Duration(seconds: 6));
    return RunResult(r.exitCode, '${r.stdout}');
  } catch (_) {
    return const RunResult(127);
  }
}

/// How far a registration got.
enum RegistrationStatus {
  /// The desktop reports the shortcut as set.
  registered,

  /// A file was written but the desktop has not loaded it yet. Log out and in,
  /// or bind it by hand.
  written,

  /// Nothing was changed. The user binds [ShortcutResult.command] by hand.
  manual,

  /// Another shortcut already uses the keys. Nothing was changed.
  conflict,

  /// Not registered.
  missing,
}

/// The outcome of [ShortcutRegistrar.apply].
class ShortcutResult {
  /// Creates a result.
  const ShortcutResult(this.status, this.desktop, this.command,
      {this.conflicts = const [], this.note = ''});

  /// How far it got.
  final RegistrationStatus status;

  /// The desktop that was handled.
  final Desktop desktop;

  /// The command line, for showing the user a manual instruction.
  final String command;

  /// Names of the shortcuts that already use the keys.
  final List<String> conflicts;

  /// An extra line for the user, such as a Hyprland config line.
  final String note;
}
