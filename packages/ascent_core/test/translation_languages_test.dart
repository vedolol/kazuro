import 'package:ascent_core/application/lyrics_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the language picker finds native and English names', () {
    expect(
      searchTranslationLanguages('Polski').map((entry) => entry.key),
      contains('pl'),
    );
    expect(
      searchTranslationLanguages('polish').map((entry) => entry.key),
      contains('pl'),
    );
    expect(
      searchTranslationLanguages('Deutsch').map((entry) => entry.key),
      contains('de'),
    );
    expect(
      searchTranslationLanguages('german').map((entry) => entry.key),
      contains('de'),
    );
  });

  test('an empty search shows every language', () {
    expect(
      searchTranslationLanguages('').length,
      lyricTranslationLanguages.length,
    );
  });
}
