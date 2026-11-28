import 'package:test/test.dart';
import 'package:vibe_limiter/vibe_limiter.dart';

void main() {
  group('LruCache', () {
    test('a read refreshes an entry; least recently used is evicted', () {
      final evicted = <String>[];
      final c = LruCache<String, int>(
          maxEntries: 3, onEvict: (k, v) => evicted.add(k));
      c.put('a', 1);
      c.put('b', 2);
      c.put('c', 3);
      expect(c.get('a'), 1);
      c.put('d', 4);
      expect(c.containsKey('b'), false);
      expect(c.keys.toList(), ['c', 'a', 'd']);
      expect(c.evictions, 1);
      expect(evicted, ['b']);
    });
    test('weight bound, replace and remove keep the weight right', () {
      final c = LruCache<String, List<int>>(
          maxEntries: 100, maxWeight: 10, weigher: (v) => v.length);
      c.put('a', List.filled(4, 0));
      c.put('b', List.filled(4, 0));
      c.put('a', List.filled(5, 0));
      expect(c.weight, lessThanOrEqualTo(10));
      c.put('c', List.filled(4, 0));
      expect(c.weight, lessThanOrEqualTo(10));
      expect(c.containsKey('a'), true);
      c.remove('a');
      expect(c.weight, 4);
      c.clear();
      expect(c.weight, 0);
      expect(c.length, 0);
    });
    test('the newest entry is kept even if heavier than the bound', () {
      final c =
          LruCache<String, int>(maxEntries: 5, maxWeight: 5, weigher: (v) => v);
      c.put('big', 50);
      expect(c.containsKey('big'), true);
      c.put('x', 1);
      expect(c.containsKey('big'), false);
    });
    test('null-safe: missing key is null; bad size throws', () {
      final c = LruCache<String, int>(maxEntries: 1);
      expect(c.get('x'), isNull);
      expect(c.remove('x'), isNull);
      expect(() => LruCache<String, int>(maxEntries: 0), throwsArgumentError);
    });
  });

  group('BoundedQueue', () {
    test('priority, de-duplication, drop lowest, never drop higher', () {
      final dropped = <String>[];
      final q =
          BoundedQueue<String>(maxPending: 2, onDrop: (k, _) => dropped.add(k));
      expect(q.add('a', 'a', pri: 0), true);
      expect(q.add('a', 'a', pri: 0), true);
      expect(q.length, 1);
      expect(q.add('b', 'b'), true);
      expect(q.add('c', 'c', pri: 0), false);
      expect(q.add('u', 'u', pri: 2), true);
      expect(dropped, ['c', 'a']);
      expect(q.dropped, 2);
      expect(q.removeFirst(), 'u');
      expect(q.removeFirst(), 'b');
      expect(q.removeFirst(), isNull);
    });
    test('equal priority runs oldest first; the newest of equals is dropped',
        () {
      final q = BoundedQueue<int>(maxPending: 3);
      q.add('1', 1);
      q.add('2', 2);
      q.add('3', 3);
      expect(q.add('4', 4, pri: 2), true); // drops the newest normal job, '3'
      expect(q.has('3'), false);
      expect(q.removeFirst(), 4);
      expect(q.removeFirst(), 1);
      expect(q.removeFirst(), 2);
    });
    test('re-adding with a higher priority raises it and keeps its place', () {
      final q = BoundedQueue<String>(maxPending: 5);
      q.add('a', 'a', pri: 0);
      q.add('b', 'b', pri: 0);
      q.add('b', 'b', pri: 2);
      expect(q.removeFirst(), 'b');
      expect(q.cancel('a'), true);
      expect(q.cancel('a'), false);
      expect(q.length, 0);
    });
    test('clear, bad size and CancelToken', () {
      final q = BoundedQueue<int>(maxPending: 2)..add('a', 1);
      q.clear();
      expect(q.length, 0);
      expect(() => BoundedQueue<int>(maxPending: 0), throwsArgumentError);
      final t = CancelToken();
      expect(t.cancelled, false);
      t.cancel();
      expect(t.cancelled, true);
    });
  });

  group('ResourceGovernor', () {
    test('adapts to foreground activity and memory', () {
      var mem = 8000;
      var busy = false;
      final g = ResourceGovernor(
          period: Duration.zero, cores: 8, memAvailableMb: () => mem)
        ..foregroundBusy = () => busy;
      expect(g.heavyWorkers, 2);
      busy = true;
      expect(g.heavyWorkers, 1);
      expect(g.pace, const Duration(milliseconds: 600));
      busy = false;
      mem = 400;
      expect(g.heavyWorkers, 1);
      expect(g.pace, const Duration(milliseconds: 900));
      mem = 200;
      expect(g.underPressure, true);
      mem = 8000;
      expect(g.underPressure, false);
      expect(g.pace, const Duration(milliseconds: 250));
    });
    test('few cores or unknown memory stay at one worker', () {
      expect(
          ResourceGovernor(
              period: Duration.zero,
              cores: 2,
              memAvailableMb: () => 8000).heavyWorkers,
          1);
      final g = ResourceGovernor(
          period: Duration.zero, cores: 8, memAvailableMb: () => 0);
      expect(g.heavyWorkers, 1);
      expect(g.underPressure, false);
    });
    test('the result is cached within the period; thresholds are configurable',
        () {
      var mem = 8000;
      final g = ResourceGovernor(
          period: const Duration(hours: 1),
          cores: 8,
          memAvailableMb: () => mem);
      expect(g.heavyWorkers, 2);
      mem = 100;
      expect(g.heavyWorkers, 2); // cached
      final h = ResourceGovernor(
          period: Duration.zero,
          cores: 16,
          memAvailableMb: () => 9000,
          policy: const DefaultGovernorPolicy(maxWorkers: 4));
      expect(h.heavyWorkers, 4);
    });
    test('a custom policy replaces the rules', () {
      final g = ResourceGovernor(
          period: Duration.zero,
          cores: 8,
          memAvailableMb: () => 8000,
          policy: _OnBattery());
      expect(g.heavyWorkers, 1);
      expect(g.pace, const Duration(seconds: 2));
      expect(g.underPressure, true);
    });
    test('readMemAvailableMb is not negative', () {
      expect(readMemAvailableMb(), greaterThanOrEqualTo(0));
    });
  });
}

class _OnBattery extends GovernorPolicy {
  @override
  int workers(GovernorSnapshot s) => 0; // clamped to 1
  @override
  Duration pace(GovernorSnapshot s) => const Duration(seconds: 2);
  @override
  bool underPressure(GovernorSnapshot s) => true;
}
