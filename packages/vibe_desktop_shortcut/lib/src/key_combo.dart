/// A keyboard shortcut such as `Ctrl+Alt+K`: at least one modifier and
/// exactly one key (a letter, a digit, F1 to F12, or Space).
class KeyCombo {
  /// Creates a combo from already normalised parts. Prefer [parse].
  const KeyCombo(this.mods, this.key);

  /// Modifiers: any of `Ctrl`, `Alt`, `Shift`, `Meta`.
  final Set<String> mods;

  /// The key: `K`, `7`, `F5` or `Space`.
  final String key;

  /// Reads text like `Ctrl+Alt+K`. Accepts `Control`, `Super`, `Win` and
  /// `Windows` as aliases. Returns null when it is not a usable shortcut.
  static KeyCombo? parse(String raw) {
    final parts = [for (final p in raw.split('+')) p.trim()]
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.length < 2) return null;
    const alias = {
      'ctrl': 'Ctrl',
      'control': 'Ctrl',
      'alt': 'Alt',
      'shift': 'Shift',
      'meta': 'Meta',
      'super': 'Meta',
      'win': 'Meta',
      'windows': 'Meta',
    };
    final mods = <String>{};
    String? key;
    for (final p in parts) {
      final a = alias[p.toLowerCase()];
      if (a != null) {
        mods.add(a);
        continue;
      }
      if (key != null) return null;
      if (RegExp(r'^[A-Za-z0-9]$').hasMatch(p) ||
          RegExp(r'^[Ff]([1-9]|1[0-2])$').hasMatch(p)) {
        key = p.toUpperCase();
      } else if (p.toLowerCase() == 'space') {
        key = 'Space';
      } else {
        return null;
      }
    }
    if (key == null || mods.isEmpty) return null;
    return KeyCombo(mods, key);
  }

  static const _order = ['Ctrl', 'Alt', 'Shift', 'Meta'];

  List<String> get _sorted => [
        for (final m in _order)
          if (mods.contains(m)) m,
      ];

  /// `Ctrl+Alt+K`, modifiers in a fixed order.
  String get text => [..._sorted, key].join('+');

  /// Qt and KDE form (same as [text]).
  String get kde => text;

  /// GNOME form, for example `<Control><Alt>k`.
  String get gnome {
    const g = {
      'Ctrl': '<Control>',
      'Alt': '<Alt>',
      'Shift': '<Shift>',
      'Meta': '<Super>'
    };
    final k =
        key.length == 1 ? key.toLowerCase() : (key == 'Space' ? 'space' : key);
    return '${_sorted.map((m) => g[m]).join()}$k';
  }

  /// Hyprland bind form, for example `CTRL ALT, K`.
  String get hypr {
    const h = {'Ctrl': 'CTRL', 'Alt': 'ALT', 'Shift': 'SHIFT', 'Meta': 'SUPER'};
    return '${_sorted.map((m) => h[m]).join(' ')}, ${key.toUpperCase()}';
  }

  /// Hyprland modifier mask, as `hyprctl binds` reports it.
  int get hyprMask => {'Shift': 1, 'Ctrl': 4, 'Alt': 8, 'Meta': 64}
      .entries
      .where((e) => mods.contains(e.key))
      .fold(0, (a, e) => a | e.value);

  @override
  bool operator ==(Object other) => other is KeyCombo && other.text == text;

  @override
  int get hashCode => text.hashCode;

  @override
  String toString() => text;
}
