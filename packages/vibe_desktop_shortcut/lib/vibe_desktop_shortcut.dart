/// Registers a system-wide keyboard shortcut that runs a command, on KDE
/// Plasma, GNOME and Hyprland. It checks for conflicts first and reads the
/// result back from the desktop. On any other desktop it tells you the
/// command to bind by hand.
library;

export 'src/backends.dart'
    show GnomeBackend, HyprlandBackend, KdeBackend, ShortcutBackend;
export 'src/key_combo.dart' show KeyCombo;
export 'src/model.dart'
    show
        Desktop,
        RegistrationStatus,
        RunFn,
        RunResult,
        ShortcutResult,
        ShortcutSpec,
        detectDesktop,
        runProcess;
export 'src/registrar.dart' show ShortcutRegistrar;
