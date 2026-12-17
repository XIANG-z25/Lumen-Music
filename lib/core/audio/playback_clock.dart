/// Estimates the playback position between reports from the audio engine.
///
/// The engine reports its position tens of times per second. Extrapolating
/// from the last report instead lets those reports be switched off entirely
/// while nothing on screen needs them.
class PlaybackClock {
  PlaybackClock({Duration Function()? now}) : _now = now ?? _monotonicNow();

  static Duration Function() _monotonicNow() {
    final watch = Stopwatch()..start();
    return () => watch.elapsed;
  }

  final Duration Function() _now;

  Duration _anchorPosition = Duration.zero;
  late Duration _anchorTime = _now();
  bool _running = false;

  bool get isRunning => _running;

  Duration get position =>
      _running ? _anchorPosition + (_now() - _anchorTime) : _anchorPosition;

  /// Re-anchors the clock to a position known to be exact right now.
  void sync(Duration position) {
    _anchorPosition = position.isNegative ? Duration.zero : position;
    _anchorTime = _now();
  }

  void setRunning(bool running) {
    if (running == _running) return;
    sync(position);
    _running = running;
  }
}
