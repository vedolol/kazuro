import 'package:ascent_core/data/datasources/artist_profile_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a name shared by duplicate profiles finds the real artist', () async {
    final artist = await ArtistProfileService().artistMatchingQuery(
      'xxxtentacion',
    );
    expect(artist?.deezerId, 9822974);
    expect(artist!.fans, greaterThan(1000000));
  });
}
