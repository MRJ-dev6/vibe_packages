/// A flag a running job can check to stop early.
class CancelToken {
  bool _cancelled = false;

  /// True after [cancel] was called.
  bool get cancelled => _cancelled;

  /// Asks the job to stop.
  void cancel() => _cancelled = true;
}

/// A bounded queue of jobs with priorities.
///
/// - Adding a key that is already queued does not add a second job. The
///   higher priority wins.
/// - When the queue is full, the lowest-priority job (the newest among equals)
///   is dropped to make room. A new job that is not higher than everything
///   queued is rejected instead. [onDrop] reports every drop, so nothing
///   disappears silently.
/// - [removeFirst] returns the highest priority job, oldest first.
class BoundedQueue<T> {
  /// Creates a queue holding at most [maxPending] jobs.
  BoundedQueue({required this.maxPending, this.onDrop}) {
    if (maxPending < 1) {
      throw ArgumentError.value(maxPending, 'maxPending', 'must be at least 1');
    }
  }

  /// Most jobs kept.
  final int maxPending;

  /// Called with the key and item of every job that was dropped or rejected.
  final void Function(String key, T item)? onDrop;

  final Map<String, ({T item, int pri, int seq})> _jobs = {};
  int _seq = 0;

  /// How many jobs were dropped or rejected so far.
  int dropped = 0;

  /// Number of queued jobs.
  int get length => _jobs.length;

  /// Whether a job with [key] is queued.
  bool has(String key) => _jobs.containsKey(key);

  /// Queues [item] under [key]. A higher [pri] runs first (for example
  /// 2 user request, 1 normal, 0 background).
  ///
  /// Returns false when the item was rejected because the queue is full of
  /// jobs with an equal or higher priority.
  bool add(String key, T item, {int pri = 1}) {
    final ex = _jobs[key];
    if (ex != null) {
      if (pri > ex.pri) _jobs[key] = (item: ex.item, pri: pri, seq: ex.seq);
      return true;
    }
    if (_jobs.length >= maxPending) {
      String? worst;
      var wp = 1 << 30, ws = -1;
      _jobs.forEach((k, j) {
        if (j.pri < wp || (j.pri == wp && j.seq > ws)) {
          wp = j.pri;
          ws = j.seq;
          worst = k;
        }
      });
      if (worst == null || wp >= pri) {
        dropped++;
        onDrop?.call(key, item);
        return false;
      }
      final d = _jobs.remove(worst)!;
      dropped++;
      onDrop?.call(worst!, d.item);
    }
    _jobs[key] = (item: item, pri: pri, seq: _seq++);
    return true;
  }

  /// Removes and returns the next job, or null when empty.
  T? removeFirst() {
    String? best;
    var bp = -1, bs = 1 << 30;
    _jobs.forEach((k, j) {
      if (j.pri > bp || (j.pri == bp && j.seq < bs)) {
        bp = j.pri;
        bs = j.seq;
        best = k;
      }
    });
    if (best == null) return null;
    return _jobs.remove(best)!.item;
  }

  /// Removes the job under [key]. Returns whether one was removed.
  bool cancel(String key) => _jobs.remove(key) != null;

  /// Removes all jobs. Not counted as dropped.
  void clear() => _jobs.clear();
}
