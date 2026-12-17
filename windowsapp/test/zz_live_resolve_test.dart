import 'dart:io';

import 'package:ascent_music/application/download_controller.dart';
import 'package:ascent_core/data/datasources/artist_profile_service.dart';
import 'package:ascent_core/data/datasources/youtube_audio_service.dart';
import 'package:ascent_core/data/datasources/ytmusic_search_service.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Hits the real services (YouTube Music, yt-dlp, Deezer, MusicBrainz,
// Spotify, Wikipedia, ffmpeg). Run: flutter test test/zz_live_resolve_test.dart
// ignore_for_file: avoid_print
void main() {
  const roar = MusicTrack(
    id: 'deezer_2723422672',
    title: "I Can't Handle Change",
    artist: 'Roar',
    album: "I Can't Handle Change",
    streamUrl: '',
    duration: Duration(seconds: 198),
    source: TrackSource.deezerPreview,
  );

  test('YouTube Music finds the Roar song by ISRC quickly', () async {
    final watch = Stopwatch()..start();
    final songs = await YtMusicSearchService().searchSongs('USHM81020595');
    print('search: ${watch.elapsedMilliseconds} ms -> ${songs?.first}');
    expect(songs?.first.videoId, 'HzYrZoALCCA');
  });

  test('the Roar song resolves to a playable stream', () async {
    final youtube = YoutubeAudioService();
    await youtube.warmUp();
    for (var i = 0; i < 3; i++) {
      final watch = Stopwatch()..start();
      final resolved = await youtube.resolveCatalogSong(
        roar,
        isrc: 'USHM81020595',
      );
      print(
        'resolve #$i: ${watch.elapsedMilliseconds} ms '
        '-> ${resolved?.extraMetadata?['resolvedVideoId']}',
      );
      expect(resolved?.streamUrl, startsWith('https://'));
      youtube.forgetStream('HzYrZoALCCA');
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('artist profile has stats from every source', () async {
    final service = ArtistProfileService();
    final watch = Stopwatch()..start();
    final profile = await service.loadProfile(92059442);
    final basic = watch.elapsedMilliseconds;
    final details = await service.loadDetails(92059442, 'Roar');
    print(
      'profile $basic ms, details ${watch.elapsedMilliseconds} ms: '
      '${profile?.name}, ${profile?.deezerFans} fans, '
      '${profile?.topTracks.length} top, ${profile?.albums.length} albums, '
      '${profile?.related.length} related | ${details.monthlyListeners} '
      'monthly, ${details.type}, ${details.area}, since ${details.beginYear}, '
      '${details.genres}, bio ${details.bio?.length} chars',
    );
    expect(profile?.topTracks, isNotEmpty);
    expect(details.monthlyListeners, isNotNull);

    final swift = await service.artistMatchingQuery('taylor swift');
    expect(swift?.name, 'Taylor Swift');
    final swiftDetails = await service.loadDetails(swift!.deezerId, swift.name);
    print(
      'Taylor Swift: ${swiftDetails.monthlyListeners} monthly, '
      '${swiftDetails.area}, ${swiftDetails.genres}, '
      'bio ${swiftDetails.bio?.substring(0, 60)}',
    );
    expect(
      await service.artistMatchingQuery('sad songs about rain at night'),
      isNull,
    );
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('a song downloads as a tagged MP3', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final folder = await Directory.systemTemp.createTemp('ascent_dl_test');
    final controller = container.read(downloadControllerProvider.notifier);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    const track = MusicTrack(
      id: 'yt_HzYrZoALCCA',
      title: "I Can't Handle Change",
      artist: 'Roar',
      album: '',
      artUrl: 'https://i.ytimg.com/vi/HzYrZoALCCA/hqdefault.jpg',
      streamUrl: 'HzYrZoALCCA',
      duration: Duration(seconds: 199),
      source: TrackSource.streamFull,
      extraMetadata: {'videoId': 'HzYrZoALCCA'},
    );
    final watch = Stopwatch()..start();
    await controller.download(
      track,
      format: DownloadFormat.mp3,
      folder: folder.path,
    );
    final job = container.read(downloadControllerProvider).jobFor(track.id);
    print(
      'download ${watch.elapsedMilliseconds} ms: ${job?.stage} '
      '${job?.path} ${job?.error}',
    );
    expect(job?.stage, DownloadStage.done);
    final file = File(job!.path!);
    expect(file.path, endsWith("Roar - I Can't Handle Change.mp3"));
    expect(file.lengthSync(), greaterThan(1000000));
    final probe = await Process.run('ffprobe', [
      '-v',
      'error',
      '-show_entries',
      'format_tags=title,artist:stream=codec_name',
      '-of',
      'compact',
      file.path,
    ]);
    print(probe.stdout);
    expect(probe.stdout as String, contains('mp3'));
    expect(probe.stdout as String, contains('Roar'));

    // Original format keeps YouTube's audio as-is
    await controller.download(
      track,
      format: DownloadFormat.original,
      folder: folder.path,
    );
    final original = container
        .read(downloadControllerProvider)
        .jobFor(track.id);
    print('original: ${original?.stage} ${original?.path} ${original?.error}');
    expect(original?.path, endsWith('.opus'));
    await folder.delete(recursive: true);
  }, timeout: const Timeout(Duration(minutes: 4)));
}
