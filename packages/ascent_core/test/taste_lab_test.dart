import 'package:flutter_test/flutter_test.dart';

import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_core/application/taste_lab.dart';
import 'package:ascent_core/domain/models/music_track.dart';

void main() {
  const first = MusicTrack(
    id: 'first',
    title: 'First',
    artist: 'Alpha',
    album: 'One',
    streamUrl: '',
    duration: Duration(minutes: 3),
    source: TrackSource.deezerPreview,
  );
  const second = MusicTrack(
    id: 'second',
    title: 'Second',
    artist: 'Beta',
    album: 'Two',
    streamUrl: '',
    duration: Duration(minutes: 4),
    source: TrackSource.deezerPreview,
  );

  test('Taste Lab merges personal signals without duplicate songs', () {
    final tracks = tasteLabTracks(
      const LibraryState(
        likedTracks: [first],
        recentlyPlayed: [first, second],
      ),
    );

    expect(tracks, [first, second]);
  });

  test('Taste Lab begins with up to three artist anchors', () {
    const anchors = [
      TasteAnchor(name: 'Alpha', sample: first),
      TasteAnchor(name: 'Beta', sample: second),
    ];

    expect(effectiveTasteSelection(anchors, const {}), {'Alpha', 'Beta'});
    expect(effectiveTasteSelection(anchors, const {'Beta'}), {'Beta'});
  });
}
