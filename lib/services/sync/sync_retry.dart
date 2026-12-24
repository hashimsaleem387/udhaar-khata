import 'dart:async';

/// Tries again by itself after a sync problem: soon at first, then less
/// and less often, so a problem that stays costs little battery and
/// internet. One success starts the waiting times from the beginning.
class SyncRetry {
  SyncRetry(this._job);

  static const List<Duration> waits = [
    Duration(seconds: 5),
    Duration(seconds: 15),
    Duration(minutes: 1),
    Duration(minutes: 5),
  ];

  final Future<void> Function() _job;
  Timer? _timer;
  int _tries = 0;

  bool get isWaiting => _timer != null;

  /// Something failed: plan the next try (once, however many parts
  /// failed together).
  void failed() {
    if (_timer != null) return;
    final Duration wait =
        waits[_tries < waits.length ? _tries : waits.length - 1];
    _tries++;
    _timer = Timer(wait, () {
      _timer = null;
      unawaited(_job());
    });
  }

  /// Everything works again.
  void worked() {
    _timer?.cancel();
    _timer = null;
    _tries = 0;
  }
}
