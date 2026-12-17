import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ascent_core/application/artist_credits.dart';
import 'package:ascent_core/data/datasources/deezer_credits_service.dart';
import 'package:ascent_core/domain/models/music_track.dart';

MusicTrack _song(String id, String artist, {Map<String, dynamic>? meta}) =>
    MusicTrack(
      id: id,
      title: 'Song $id',
      artist: artist,
      album: '',
      streamUrl: '',
      duration: const Duration(minutes: 3),
      source: TrackSource.deezerPreview,
      extraMetadata: meta,
    );

/// Answers from a fixed table and remembers what was asked.
class _FakeCredits extends DeezerCreditsService {
  final Map<String, List<SongArtist>> table;
  final List<List<String>> asked = [];

  _FakeCredits(this.table);

  @override
  Future<Map<String, List<SongArtist>>> artistsFor(List<String> ids) async {
    asked.add(ids);
    return {for (final id in ids) id: ?table[id]};
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the web API answer lists every artist once, main first', () {
    final songs = DeezerCreditsService.parseWebSongs({
      'results': {
        'data': [
          {
            'SNG_ID': '398055742',
            'ARTISTS': [
              {'ART_ID': '9822974', 'ART_NAME': 'XXXTentacion'},
              {'ART_ID': '11934257', 'ART_NAME': 'Trippie Redd'},
              {'ART_ID': '11934257', 'ART_NAME': 'trippie redd'},
            ],
          },
          {'SNG_ID': '1', 'ARTISTS': []},
        ],
      },
    });
    expect(songs.keys, ['398055742']);
    expect(songs['398055742'], [
      (id: 9822974, name: 'XXXTentacion'),
      (id: 11934257, name: 'Trippie Redd'),
    ]);
  });

  test('songs shown are looked up together, once', () async {
    final service = _FakeCredits({
      '1': [(id: 10, name: 'A'), (id: 11, name: 'B')],
      '2': [(id: 12, name: 'C')],
    });
    final credits = ArtistCreditsController(service: service);
    final a = _song('deezer_1', 'A');
    final c = _song('deezer_2', 'C');
    credits.request(a);
    credits.request(c);
    credits.request(a);
    // Not Deezer songs, or ones that brought their artists along
    credits.request(_song('yt_x', 'Someone'));
    credits.request(
      _song(
        'deezer_3',
        'D',
        meta: {
          'artists': [
            [13, 'D'],
            [14, 'E'],
          ],
        },
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 400));

    expect(service.asked, [
      ['1', '2'],
    ]);
    expect(artistNamesOf(a, credits.state), 'A, B');
    expect(artistNamesOf(c, credits.state), 'C');

    credits.request(a);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(service.asked.length, 1);
    credits.dispose();
  });

  test('without a lookup a song shows what it has', () {
    expect(artistNamesOf(_song('yt_x', 'Someone'), const {}), 'Someone');
    expect(
      artistNamesOf(
        _song(
          'deezer_3',
          'D',
          meta: {
            'artists': [
              [13, 'D'],
              [14, 'E'],
            ],
          },
        ),
        const {},
      ),
      'D, E',
    );
  });
}
