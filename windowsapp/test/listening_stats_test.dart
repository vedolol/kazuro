import 'package:ascent_core/application/listening_stats.dart';
import 'package:flutter_test/flutter_test.dart';

TrackListeningStat _track(
  String id,
  String artist, {
  int plays = 1,
  int seconds = 60,
}) {
  return TrackListeningStat(
    id: id,
    title: 'Song $id',
    artist: artist,
    artUrl: null,
    plays: plays,
    seconds: seconds,
    lastPlayed: DateTime(2026, 10, 22),
  );
}

void main() {
  test('orders top songs by plays, then listening time', () {
    final stats = ListeningStats(
      totalPlays: 7,
      totalSeconds: 900,
      tracks: {
        'a': _track('a', 'Artist A', plays: 2, seconds: 400),
        'b': _track('b', 'Artist B', plays: 4, seconds: 300),
        'c': _track('c', 'Artist A', plays: 1, seconds: 200),
      },
    );
    expect(stats.mostPopular?.id, 'b');
    expect(stats.topTracks.map((t) => t.id), ['b', 'a', 'c']);
  });

  test('aggregates artists and survives a JSON roundtrip', () {
    final stats = ListeningStats(
      totalPlays: 7,
      totalSeconds: 900,
      tracks: {
        'a': _track('a', 'Artist A', plays: 2, seconds: 400),
        'b': _track('b', 'Artist B', plays: 4, seconds: 300),
        'c': _track('c', 'Artist A', plays: 1, seconds: 200),
      },
    );
    expect(stats.topArtists.first.name, 'Artist B');
    expect(stats.topArtists.first.plays, 4);
    expect(stats.topArtists[1].plays, 3);
    final restored = ListeningStats.fromJson(stats.toJson());
    expect(restored.totalPlays, 7);
    expect(restored.totalSeconds, 900);
    expect(restored.mostPopular?.id, 'b');
  });
}
