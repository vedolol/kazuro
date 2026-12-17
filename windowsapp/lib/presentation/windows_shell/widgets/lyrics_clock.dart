/// A smooth playback clock for synced lyrics.
///
/// The player reports its position irregularly and with jitter. Showing those
/// reports directly makes words jump; snapping to them makes words flash dim
/// and refill. This clock runs at the playback speed every frame and steers
/// toward the reported position by running slightly faster or slower (at most
/// [maxCorrection]), so it never goes backwards and never races. Only a real
/// jump (a seek) is followed at once.
class LyricsClock {
  /// How far past the last report the clock keeps going, so lyrics freeze
  /// rather than run ahead when audio stalls.
  static const maxExtrapolation = Duration(milliseconds: 1500);

  /// Differences larger than this are seeks: follow them at once.
  static const snapThreshold = Duration(milliseconds: 700);

  /// The most the clock speeds up or slows down to close a gap (0.2 = 20%).
  static const maxCorrection = 0.2;

  /// Time to close a gap: a 100 ms gap gets a 10% correction.
  static const _correctionSeconds = 1.0;

  Duration _base = Duration.zero;
  DateTime _baseAt = DateTime.fromMillisecondsSinceEpoch(0);
  Duration _value = Duration.zero;
  bool _playing = false;

  Duration get value => _value;

  /// Starts from [position] with no easing (first show, track change).
  void reset(Duration position, DateTime now, {required bool playing}) {
    _base = position;
    _baseAt = now;
    _value = position;
    _playing = playing;
  }

  /// A report from the player. Reports that repeat the last position (e.g.
  /// only the buffering flag changed) don't restart extrapolation, which
  /// would pull the clock back to a stale position.
  void report(Duration position, DateTime now, {required bool playing}) {
    final resumed = playing && !_playing;
    if (position != _base || resumed) {
      _base = position;
      _baseAt = now;
    }
    _playing = playing;
    final gap = (position - _value).abs();
    if (!playing || gap > snapThreshold) _value = position;
  }

  /// Advances by one frame of [frame] real time and returns the position.
  Duration tick(DateTime now, Duration frame, {double speed = 1.0}) {
    if (!_playing || frame <= Duration.zero) return _value;
    var elapsed = now.difference(_baseAt);
    if (elapsed < Duration.zero) elapsed = Duration.zero;
    final stalled = elapsed >= maxExtrapolation;
    if (stalled) elapsed = maxExtrapolation;
    final target = _base + elapsed * speed;
    final error = target - _value;

    if (error.abs() > snapThreshold) {
      _value = target;
      return _value;
    }
    final correction = (error.inMicroseconds / 1e6 / _correctionSeconds).clamp(
      -maxCorrection,
      maxCorrection,
    );
    var next = _value + frame * (speed * (1 + correction));
    // While audio is stalled, stop at the last known point instead of
    // creeping on.
    if (stalled && next > target) next = _value > target ? _value : target;
    if (next > _value) _value = next;
    return _value;
  }
}
