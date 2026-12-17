import 'package:ascent_music/presentation/windows_shell/widgets/lyrics_clock.dart';
import 'package:flutter_test/flutter_test.dart';

const frame = Duration(microseconds: 6944); // 144 Hz

void main() {
  late LyricsClock clock;
  late DateTime t;

  setUp(() {
    clock = LyricsClock();
    t = DateTime(2026);
    clock.reset(const Duration(seconds: 10), t, playing: true);
  });

  /// Runs [d] of frames; returns the largest single-frame step.
  Duration run(Duration d) {
    var maxStep = Duration.zero;
    final end = t.add(d);
    while (t.isBefore(end)) {
      t = t.add(frame);
      final before = clock.value;
      clock.tick(t, frame);
      final step = clock.value - before;
      expect(step >= Duration.zero, isTrue, reason: 'clock went backwards');
      if (step > maxStep) maxStep = step;
    }
    return maxStep;
  }

  test('runs at playback speed between reports', () {
    run(const Duration(seconds: 1));
    expect(clock.value.inMilliseconds, closeTo(11000, 15));
  });

  test('a buffering-only update does not pull the clock back', () {
    run(const Duration(milliseconds: 900));
    // Same position as last time, only the buffering flag changed
    clock.report(const Duration(seconds: 10), t, playing: true);
    final before = clock.value;
    run(const Duration(milliseconds: 100));
    expect(clock.value > before, isTrue);
    expect(clock.value.inMilliseconds, closeTo(11000, 10));
  });

  test('jittery reports never move it backwards or race ahead', () {
    var pos = const Duration(seconds: 10);
    for (var i = 0; i < 40; i++) {
      final maxStep = run(const Duration(milliseconds: 100));
      pos += const Duration(milliseconds: 100);
      final jitter = Duration(milliseconds: i.isEven ? 60 : -60);
      clock.report(pos + jitter, t, playing: true);
      // Never faster than speed + max correction
      expect(
        maxStep.inMicroseconds,
        lessThanOrEqualTo(
          (frame.inMicroseconds * (1 + LyricsClock.maxCorrection)).ceil() + 1,
        ),
      );
    }
    expect((clock.value - pos).inMilliseconds.abs(), lessThan(120));
  });

  test('a lagging clock catches up gently, not in one go', () {
    // The player turns out to be 400 ms further than the clock
    final start = t;
    var maxStep = Duration.zero;
    for (var i = 0; i < 40; i++) {
      final pos = const Duration(milliseconds: 10400) + t.difference(start);
      clock.report(pos, t, playing: true);
      final step = run(const Duration(milliseconds: 100));
      if (step > maxStep) maxStep = step;
    }
    expect(maxStep.inMicroseconds, lessThan(frame.inMicroseconds * 1.25));
    final expected = 10400 + t.difference(start).inMilliseconds;
    expect(clock.value.inMilliseconds, closeTo(expected, 60));
  });

  test('a seek is followed at once', () {
    clock.report(const Duration(seconds: 60), t, playing: true);
    expect(clock.value, const Duration(seconds: 60));
    clock.report(const Duration(seconds: 5), t, playing: true);
    expect(clock.value, const Duration(seconds: 5));
  });

  test('freezes when audio stalls instead of running ahead', () {
    run(const Duration(seconds: 4));
    expect(
      clock.value.inMilliseconds,
      lessThanOrEqualTo(
        10000 + LyricsClock.maxExtrapolation.inMilliseconds + 10,
      ),
    );
  });

  test('pausing holds the reported position', () {
    run(const Duration(milliseconds: 300));
    clock.report(const Duration(milliseconds: 10280), t, playing: false);
    run(const Duration(seconds: 1));
    expect(clock.value, const Duration(milliseconds: 10280));
  });
}
