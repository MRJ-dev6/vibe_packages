import 'dart:io';

/// What a [GovernorPolicy] looks at when it decides.
class GovernorSnapshot {
  /// Creates a snapshot.
  const GovernorSnapshot({
    required this.cores,
    required this.memAvailableMb,
    required this.foregroundBusy,
  });

  /// CPU cores.
  final int cores;

  /// Free memory in MB, or 0 when unknown.
  final int memAvailableMb;

  /// Whether foreground work currently has priority.
  final bool foregroundBusy;
}

/// The rules a [ResourceGovernor] applies. Implement this to add your own
/// signals (battery, temperature, user settings) without changing the
/// governor.
abstract class GovernorPolicy {
  /// Creates a policy.
  const GovernorPolicy();

  /// How many CPU-heavy background jobs may run at once. At least 1.
  int workers(GovernorSnapshot s);

  /// Delay to leave between background jobs.
  Duration pace(GovernorSnapshot s);

  /// True when nonessential work should wait.
  bool underPressure(GovernorSnapshot s);
}

/// The default rules:
///
/// - 1 worker while the foreground is busy or memory is tight.
/// - [maxWorkers] only when idle, with at least [minCoresForMore] cores and
///   [plentyMemoryMb] MB free.
/// - Memory below [lowMemoryMb] forces 1 worker and a slower pace.
/// - Memory below [pressureMb] means under pressure.
///
/// Unknown memory (0) skips the memory rules.
class DefaultGovernorPolicy extends GovernorPolicy {
  /// Creates the default rules with adjustable thresholds.
  const DefaultGovernorPolicy({
    this.maxWorkers = 2,
    this.minCoresForMore = 4,
    this.plentyMemoryMb = 2048,
    this.lowMemoryMb = 600,
    this.pressureMb = 300,
    this.busyPace = const Duration(milliseconds: 600),
    this.lowMemoryPace = const Duration(milliseconds: 900),
    this.idlePace = const Duration(milliseconds: 250),
  });

  /// Worker count when idle and memory is plentiful.
  final int maxWorkers;

  /// Cores needed before more than one worker is allowed.
  final int minCoresForMore;

  /// Free memory (MB) needed before more than one worker is allowed.
  final int plentyMemoryMb;

  /// Below this free memory (MB) the policy stays minimal and slow.
  final int lowMemoryMb;

  /// Below this free memory (MB) the policy reports pressure.
  final int pressureMb;

  /// Pace while the foreground is busy.
  final Duration busyPace;

  /// Pace while memory is low.
  final Duration lowMemoryPace;

  /// Pace when idle.
  final Duration idlePace;

  @override
  int workers(GovernorSnapshot s) {
    final mem = s.memAvailableMb;
    var n = 1;
    if (!s.foregroundBusy &&
        s.cores >= minCoresForMore &&
        mem >= plentyMemoryMb) {
      n = maxWorkers;
    }
    if (mem > 0 && mem < lowMemoryMb) n = 1;
    return n;
  }

  @override
  Duration pace(GovernorSnapshot s) {
    if (s.foregroundBusy) return busyPace;
    final mem = s.memAvailableMb;
    if (mem > 0 && mem < lowMemoryMb) return lowMemoryPace;
    return idlePace;
  }

  @override
  bool underPressure(GovernorSnapshot s) =>
      s.memAvailableMb > 0 && s.memAvailableMb < pressureMb;
}

/// Decides how much background work may run, using a [GovernorPolicy] and the
/// current foreground activity, CPU cores and free memory.
///
/// The worker count is re-evaluated at most once per [period]. Where free
/// memory cannot be read (anything but Linux), it is 0 ("unknown").
class ResourceGovernor {
  /// Creates a governor. Pass [memAvailableMb] to supply your own reading,
  /// and [policy] to change the rules.
  ResourceGovernor({
    this.period = const Duration(seconds: 5),
    int? cores,
    int Function()? memAvailableMb,
    this.policy = const DefaultGovernorPolicy(),
  })  : cores = cores ?? Platform.numberOfProcessors,
        memAvailableMb = memAvailableMb ?? readMemAvailableMb;

  /// Set this: return true while foreground work (for example audio playback
  /// or user interaction) should have priority.
  bool Function() foregroundBusy = () => false;

  /// The rules.
  final GovernorPolicy policy;

  /// Minimum time between re-evaluations of [heavyWorkers].
  final Duration period;

  /// CPU cores.
  final int cores;

  /// Returns free memory in MB, or 0 when unknown.
  int Function() memAvailableMb;

  DateTime _at = DateTime.fromMillisecondsSinceEpoch(0);
  int _cached = 1;

  GovernorSnapshot _snap() => GovernorSnapshot(
        cores: cores,
        memAvailableMb: memAvailableMb(),
        foregroundBusy: foregroundBusy(),
      );

  /// How many CPU-heavy background jobs may run at once.
  int get heavyWorkers {
    final now = DateTime.now();
    if (now.difference(_at) < period) return _cached;
    _at = now;
    final n = policy.workers(_snap());
    return _cached = n < 1 ? 1 : n;
  }

  /// Delay to leave between background jobs.
  Duration get pace => policy.pace(_snap());

  /// True when nonessential work should wait.
  bool get underPressure => policy.underPressure(_snap());
}

/// Free memory (MemAvailable in /proc/meminfo) in MB, or 0 when unknown.
int readMemAvailableMb() {
  try {
    for (final l in File('/proc/meminfo').readAsLinesSync()) {
      if (l.startsWith('MemAvailable:')) {
        final kb = int.tryParse(l.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
        return kb ~/ 1024;
      }
    }
  } catch (_) {}
  return 0;
}
