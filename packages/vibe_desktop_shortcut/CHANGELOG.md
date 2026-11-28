## 0.1.1

- `ShortcutSpec.icon`: optional `Icon=` line in the KDE launcher file.
- `ShortcutSpec.displayNames` and `nameFor`: a different label per desktop.
- `ShortcutSpec.quoteExecutable`: always put the program path in double quotes, even a plain one.
- `pubspec.yaml` now declares Linux as the only platform.

## 0.1.0

- First release. Extracted from the Quick Access shortcut in the VIBE music player.
- `KeyCombo`, `ShortcutSpec`, `ShortcutRegistrar` and one `ShortcutBackend` each for KDE Plasma, GNOME and Hyprland.
