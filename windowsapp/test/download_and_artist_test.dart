import 'package:ascent_music/application/download_controller.dart';
import 'package:ascent_core/data/datasources/artist_profile_service.dart';
import 'package:ascent_core/data/datasources/youtube_audio_service.dart';
import 'package:ascent_core/data/datasources/ytmusic_search_service.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:flutter_test/flutter_test.dart';

MusicTrack _track(String artist, String title) => MusicTrack(
  id: 'x',
  title: title,
  artist: artist,
  album: '',
  streamUrl: '',
  duration: Duration.zero,
  source: TrackSource.deezerPreview,
);

void main() {
  test('small streams are probed at their end, not past it', () {
    Uri url(int clen) =>
        Uri.parse('https://x.googlevideo.com/videoplayback?clen=$clen');
    expect(YoutubeAudioService.probeRangeStart(url(808449)), 808449 - 65536);
    expect(YoutubeAudioService.probeRangeStart(url(30000)), 0);
    expect(YoutubeAudioService.probeRangeStart(url(5000000)), 1200000);
    expect(
      YoutubeAudioService.probeRangeStart(Uri.parse('https://x/y')),
      1200000,
    );
  });

  test('catalog matching accepts the song and rejects other ones', () {
    bool match(String found, int foundSec, String title, int sec) =>
        YoutubeAudioService.catalogMatch(
          foundTitle: found,
          foundDuration: Duration(seconds: foundSec),
          title: title,
          duration: Duration(seconds: sec),
        );
    expect(
      match("I Can't Handle Change", 199, "I Can't Handle Change", 198),
      isTrue,
    );
    expect(
      match('Knives For Aries', 134, "I Can't Handle Change", 198),
      isFalse,
    );
    expect(
      match("I Can't Handle Change", 230, "I Can't Handle Change", 198),
      isFalse,
    );
  });

  test('YouTube Music search results are parsed', () {
    Map<String, dynamic> column(List<String> runs) => {
      'musicResponsiveListItemFlexColumnRenderer': {
        'text': {
          'runs': [
            for (final r in runs) {'text': r},
          ],
        },
      },
    };
    final response = {
      'contents': [
        {
          'musicResponsiveListItemRenderer': {
            'playlistItemData': {'videoId': 'HzYrZoALCCA'},
            'flexColumns': [
              column(["I Can't Handle Change"]),
              column(['ROAR', ' • ', "I Can't Handle Change", ' • ', '3:19']),
            ],
          },
        },
      ],
    };
    final songs = YtMusicSearchService.parseSongs(response);
    expect(songs, hasLength(1));
    expect(songs.first.videoId, 'HzYrZoALCCA');
    expect(songs.first.artist, 'ROAR');
    expect(songs.first.duration, const Duration(minutes: 3, seconds: 19));
  });

  test('monthly listeners are read from the Spotify page', () {
    expect(
      ArtistProfileService.parseMonthlyListeners(
        '<meta property="og:description" '
        'content="Artist · 5.1M monthly listeners."/>',
      ),
      '5.1M',
    );
    expect(ArtistProfileService.parseMonthlyListeners('<html></html>'), isNull);
  });

  test('download file names are safe for Windows', () {
    expect(
      DownloadController.fileNameFor(_track('AC/DC', 'Back In Black?')),
      'AC_DC - Back In Black_',
    );
    expect(DownloadController.fileNameFor(_track('', 'Song. ')), 'Song');
    expect(
      DownloadController.fileNameFor(
        _track('AC/DC', 'Back In Black?'),
        speed: 0.8,
      ),
      'AC_DC - Back In Black_ (0.8x)',
    );
  });

  test('download speed survives the history round-trip', () {
    final job = DownloadJob(
      track: _track('Artist', 'Song'),
      format: DownloadFormat.mp3,
      stage: DownloadStage.done,
      speed: 0.8,
      keepPitch: true,
    );
    final restored = DownloadJob.fromJson(job.toJson())!;
    expect(restored.speed, 0.8);
    expect(restored.keepPitch, isTrue);
  });
}
