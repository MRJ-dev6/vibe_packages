/// Small resource limiters for background work in Dart apps: a weighted LRU
/// cache, a bounded priority queue with de-duplication and visible drops, and
/// a governor that picks how many background workers may run.
///
/// ```dart
/// final queue = BoundedQueue<String>(maxPending: 100);
/// queue.add('song-1', '/music/a.mp3', pri: 0);
/// final governor = ResourceGovernor()..foregroundBusy = () => isPlaying;
/// final workers = governor.heavyWorkers; // 1 or 2
/// ```
library;

export 'src/governor.dart'
    show
        DefaultGovernorPolicy,
        GovernorPolicy,
        GovernorSnapshot,
        ResourceGovernor,
        readMemAvailableMb;
export 'src/lru_cache.dart' show LruCache;
export 'src/queue.dart' show BoundedQueue, CancelToken;
