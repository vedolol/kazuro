import 'package:ascent_core/domain/models/lyric_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('zero-duration words still animate', () {
    final word = LyricWord(
      text: 'hey',
      startTime: const Duration(seconds: 1),
      endTime: const Duration(seconds: 1),
    );
    expect(word.getProgress(const Duration(seconds: 1)), 0);
    expect(
      word.getProgress(const Duration(milliseconds: 1080)),
      closeTo(0.5, 0.001),
    );
    expect(word.getProgress(const Duration(milliseconds: 1160)), 1);
  });
}
