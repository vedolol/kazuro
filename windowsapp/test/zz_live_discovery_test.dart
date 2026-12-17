import 'package:ascent_core/application/recommendations.dart';
import 'package:ascent_core/data/datasources/audio_analysis_service.dart';
import 'package:ascent_core/data/datasources/discovery_service.dart';
import 'package:ascent_core/data/datasources/ffmpeg_service.dart';
import 'package:ascent_core/data/datasources/youtube_audio_service.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:flutter_test/flutter_test.dart';

// Live checks against Deezer, MusicBrainz and YouTube.
// ignore_for_file: avoid_print
void main() {
  final service = DiscoveryService();

  test('an album page loads with its songs', () async {
    final album = await service.loadAlbum(302127); // Daft Punk - Discovery
    print(
      '${album?.title} · ${album?.artistName} · ${album?.year} · '
      '${album?.label} · ${album?.tracks.length} songs · ${album?.genres}',
    );
    expect(album?.tracks.length, greaterThan(10));
    expect(album!.tracks.first.extraMetadata?['deezerAlbumId'], 302127);
    expect(album.tracks.first.album, album.title);
  });

  test('new releases come from the given artists, newest first', () async {
    final id = await service.artistIdFor('Taylor Swift');
    final releases = await service.newReleases([
      (id: id!, name: 'Taylor Swift'),
    ], within: const Duration(days: 3650));
    print(
      releases.take(3).map((r) => '${r.album.releaseDate} ${r.album.title}'),
    );
    expect(releases, isNotEmpty);
    expect(
      releases.first.album.releaseDate!.compareTo(
        releases.last.album.releaseDate!,
      ),
      greaterThanOrEqualTo(0),
    );
  });

  test('credits list writers and producers', () async {
    const track = MusicTrack(
      id: 'deezer_3135556',
      title: 'Harder, Better, Faster, Stronger',
      artist: 'Daft Punk',
      album: '',
      streamUrl: '',
      duration: Duration(seconds: 224),
      source: TrackSource.deezerPreview,
    );
    final credits = await service.credits(track);
    print('${credits.roles} ${credits.label} ${credits.bpm}');
    expect(credits.roles['Written by'], contains('Thomas Bangalter'));
    expect(credits.roles['Produced by'], isNotEmpty);
  }, timeout: const Timeout(Duration(seconds: 40)));

  test('credits work for a YouTube song too', () async {
    const track = MusicTrack(
      id: 'yt_HzYrZoALCCA',
      title: "I Can't Handle Change",
      artist: 'Roar',
      album: '',
      streamUrl: 'HzYrZoALCCA',
      duration: Duration(seconds: 199),
      source: TrackSource.streamFull,
    );
    final credits = await service.credits(track);
    print('${credits.roles} ${credits.releaseDate} ${credits.isrc}');
    expect(credits.isrc, isNotNull);
  }, timeout: const Timeout(Duration(seconds: 40)));

  test('radio finds similar songs', () async {
    const seed = MusicTrack(
      id: 'deezer_3135556',
      title: 'Harder, Better, Faster, Stronger',
      artist: 'Daft Punk',
      album: '',
      streamUrl: '',
      duration: Duration(seconds: 224),
      source: TrackSource.deezerPreview,
      extraMetadata: {'deezerArtistId': 27},
    );
    final found = await RecommendationService().forTracks([seed], limit: 25);
    print(found.take(5).map((t) => '${t.artist} - ${t.title}'));
    expect(found.length, greaterThan(10));
  });

  test('a YouTube stream is analysed for silence and loudness', () async {
    final url = await YoutubeAudioService().getAudioStreamUrl('HzYrZoALCCA');
    expect(url, isNotNull);
    final watch = Stopwatch()..start();
    final result = await AudioAnalysisService(FfmpegService()).analyze(
      'yt',
      url!,
      const Duration(seconds: 199),
      silence: true,
      loudness: true,
    );
    print('analysis ${watch.elapsedMilliseconds} ms: $result');
    expect(result?.loudness, isNotNull);
  }, timeout: const Timeout(Duration(minutes: 1)));
}
