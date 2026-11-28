import 'dart:io';

import 'backends.dart';
import 'key_combo.dart';
import 'model.dart';

/// Registers a system-wide shortcut with the user's desktop.
///
/// A Wayland app cannot grab keys globally, and a background process kept
/// only for a hotkey costs memory. So the shortcut is registered with the
/// desktop itself, and the desktop runs your command when the keys are
/// pressed. Every command is a fixed program with fixed arguments.
///
/// ```dart
/// final registrar = ShortcutRegistrar();
/// final result = await registrar.apply(
///   ShortcutSpec(id: 'myapp-quick', name: 'MyApp Quick', executable: '/usr/bin/myapp', args: ['--quick']),
///   KeyCombo.parse('Ctrl+Alt+K')!,
/// );
/// print(result.status);
/// ```
class ShortcutRegistrar {
  /// Creates a registrar. By default it reads the real environment and uses
  /// the three built-in backends. Pass [env], [home] and [run] to test, and
  /// [backends] to replace or extend the backends.
  ShortcutRegistrar(
      {Map<String, String>? env,
      String? home,
      RunFn? run,
      List<ShortcutBackend>? backends})
      : env = env ?? Platform.environment,
        backends = backends ??
            [
              KdeBackend(
                  home: home ?? (env ?? Platform.environment)['HOME'] ?? '',
                  run: run ?? runProcess),
              GnomeBackend(run: run ?? runProcess),
              HyprlandBackend(run: run ?? runProcess),
            ];

  /// Environment used to detect the desktop.
  final Map<String, String> env;

  /// The available backends.
  final List<ShortcutBackend> backends;

  /// The detected desktop.
  Desktop get desktop => detectDesktop(env);

  ShortcutBackend? get _backend {
    for (final b in backends) {
      if (b.desktop == desktop) return b;
    }
    return null;
  }

  /// Names of other shortcuts that already use [key] (best effort).
  Future<List<String>> conflicts(ShortcutSpec spec, KeyCombo key) async =>
      await _backend?.conflicts(spec, key) ?? [];

  /// Registers [spec] on [key]. If another shortcut already uses the keys it
  /// changes nothing and returns [RegistrationStatus.conflict]. On an
  /// unsupported desktop it changes nothing and returns
  /// [RegistrationStatus.manual].
  Future<ShortcutResult> apply(ShortcutSpec spec, KeyCombo key) async {
    final b = _backend;
    if (b == null) {
      return ShortcutResult(RegistrationStatus.manual, desktop, spec.command);
    }
    final c = await b.conflicts(spec, key);
    if (c.isNotEmpty) {
      return ShortcutResult(RegistrationStatus.conflict, desktop, spec.command,
          conflicts: c);
    }
    return b.register(spec, key);
  }

  /// What the desktop has for [spec] now.
  Future<RegistrationStatus> verify(ShortcutSpec spec, [KeyCombo? key]) async =>
      await _backend?.verify(spec, key) ?? RegistrationStatus.missing;
}
