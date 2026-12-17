import 'package:ascent_core/application/recommendations.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:flutter_test/flutter_test.dart';

MusicTrack _track(String id, String artist, {String? title}) => MusicTrack(
  id: id,
  title: title ?? id,
  artist: artist,
  album: '',
  streamUrl: 'https://example.test/$id',
  duration: const Duration(minutes: 3),
  source: TrackSource.deezerPreview,
);

void main() {
  test(
    'recommendations interleave artists, dedupe songs and cap each artist',
    () {
      final result = RecommendationService.mergeRecommendations(
        [
          [
            _track('a1', 'Artist A'),
            _track('a2', 'Artist A'),
            _track('a3', 'Artist A'),
          ],
          [
            _track('b1', 'Artist B'),
            _track('b2', 'Artist B'),
            _track('b3', 'Artist B', title: 'Known'),
          ],
        ],
        exclude: [_track('known', 'Artist B', title: 'Known')],
      );

      expect(result.map((track) => track.id), ['a1', 'b1', 'a2', 'b2']);
    },
  );

  test('seed artists prefer frequent artists and rotate on refresh', () {
    final tracks = [
      _track('a1', 'Artist A'),
      _track('a2', 'Artist A'),
      _track('b1', 'Artist B'),
      _track('c1', 'Artist C'),
    ];

    expect(
      RecommendationService.seedArtists(
        tracks,
        count: 2,
      ).map((seed) => seed.name),
      ['Artist A', 'Artist B'],
    );
    expect(
      RecommendationService.seedArtists(
        tracks,
        count: 2,
        round: 1,
      ).map((seed) => seed.name),
      ['Artist C', 'Artist A'],
    );
  });
}
