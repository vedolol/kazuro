import 'package:flutter_test/flutter_test.dart';

import 'package:ascent_core/data/datasources/deezer_credits_service.dart';

// Hits Deezer. Run: flutter test -j 1 test/zz_live_credits_test.dart
// ignore_for_file: avoid_print
void main() {
  test('songs get all their artists in one request', () async {
    final service = DeezerCreditsService();
    final watch = Stopwatch()..start();
    // Fuck Love, Die With A Smile, Harder Better Faster Stronger
    final found = await service.artistsFor([
      '398055742',
      '2947516331',
      '3135556',
    ]);
    print('${watch.elapsedMilliseconds} ms: $found');
    expect(found.length, 3);
    expect(
      [for (final artist in found['3135556']!) artist.name],
      ['Daft Punk'],
    );
    expect(found.values.where((artists) => artists.length > 1).length, 2);
  });
}
