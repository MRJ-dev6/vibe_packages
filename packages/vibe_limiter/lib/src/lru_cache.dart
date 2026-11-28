import 'dart:collection';

/// A least-recently-used map bounded by entry count and, optionally, by total
/// weight (for example bytes).
///
/// Reading an entry with [get] marks it as recently used. When a bound is
/// exceeded the least recently used entries are removed first. The newest
/// entry is never evicted by its own insertion, so a single value heavier than
/// [maxWeight] is still kept until the next insert.
class LruCache<K, V> {
  /// Creates a cache holding at most [maxEntries] entries.
  ///
  /// Set [maxWeight] above 0 together with [weigher] to also bound the total
  /// weight. [onEvict] is called for every entry removed by a bound.
  LruCache({
    required this.maxEntries,
    this.maxWeight = 0,
    this.weigher,
    this.onEvict,
  }) {
    if (maxEntries < 1) {
      throw ArgumentError.value(maxEntries, 'maxEntries', 'must be at least 1');
    }
  }

  /// Most entries kept.
  final int maxEntries;

  /// Largest total weight kept. 0 means no weight bound.
  final int maxWeight;

  /// Weight of one value. Needed when [maxWeight] is set.
  final int Function(V value)? weigher;

  /// Called when an entry is evicted to stay within the bounds.
  final void Function(K key, V value)? onEvict;

  final LinkedHashMap<K, V> _m = LinkedHashMap<K, V>();
  int _weight = 0;

  /// How many entries were evicted so far.
  int evictions = 0;

  /// Number of entries.
  int get length => _m.length;

  /// Current total weight (0 without a [weigher]).
  int get weight => _weight;

  /// Whether [key] is present. Does not mark it as used.
  bool containsKey(K key) => _m.containsKey(key);

  /// The keys, least recently used first.
  Iterable<K> get keys => _m.keys;

  /// Returns the value for [key] and marks it as most recently used.
  V? get(K key) {
    if (!_m.containsKey(key)) return null;
    final v = _m.remove(key) as V;
    _m[key] = v;
    return v;
  }

  /// Adds or replaces [key], then evicts as needed.
  void put(K key, V value) {
    if (_m.containsKey(key)) {
      _weight -= weigher?.call(_m.remove(key) as V) ?? 0;
    }
    _m[key] = value;
    _weight += weigher?.call(value) ?? 0;
    _trim();
  }

  /// Removes [key] and returns its value, or null.
  V? remove(K key) {
    if (!_m.containsKey(key)) return null;
    final v = _m.remove(key) as V;
    _weight -= weigher?.call(v) ?? 0;
    return v;
  }

  /// Removes everything. Does not count as eviction.
  void clear() {
    _m.clear();
    _weight = 0;
  }

  void _trim() {
    while (_m.length > 1 &&
        (_m.length > maxEntries || (maxWeight > 0 && _weight > maxWeight))) {
      final k = _m.keys.first;
      final v = _m.remove(k) as V;
      _weight -= weigher?.call(v) ?? 0;
      evictions++;
      onEvict?.call(k, v);
    }
  }
}
