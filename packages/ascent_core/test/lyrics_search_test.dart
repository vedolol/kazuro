import 'package:ascent_core/application/lyrics_search_controller.dart';
import 'package:ascent_core/data/datasources/lyrics_com_service.dart';
import 'package:ascent_core/domain/models/lyric_models.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _NoWebSearch implements LyricsWebSearch {
  @override
  Future<List<WebLyricResult>> search(String query) async => const [];
}

class _FakeWebSearch implements LyricsWebSearch {
  @override
  Future<List<WebLyricResult>> search(String query) async => const [
    WebLyricResult(
      id: '42',
      title: 'Web Song',
      artist: 'Web Artist',
      excerpt: 'A line found on the web',
      url: 'https://www.lyrics.com/lyric-lf/42/Web+Artist/Web+Song',
    ),
  ];
}

ProviderContainer _container({LyricsWebSearch? webSearch}) => ProviderContainer(
  overrides: [
    lyricsWebSearchProvider.overrideWithValue(webSearch ?? _NoWebSearch()),
    lyricsWebTrackResolverProvider.overrideWithValue(
      (result) async => MusicTrack(
        id: 'web_${result.id}',
        title: result.title,
        artist: result.artist,
        album: '',
        streamUrl: 'https://example.com/song.mp3',
        duration: const Duration(minutes: 3),
        source: TrackSource.streamFull,
      ),
    ),
  ],
);

MusicTrack _track(String id, String title) => MusicTrack(
  id: id,
  title: title,
  artist: 'Artist',
  album: 'Album',
  streamUrl: '',
  duration: const Duration(minutes: 3),
  source: TrackSource.streamFull,
);

LyricsDocument _lyrics(String line) => LyricsDocument(
  lines: [
    LyricLine(
      startTime: Duration.zero,
      endTime: const Duration(seconds: 4),
      rawText: line,
      words: const [],
    ),
  ],
);

void main() {
  test('normalizes case, punctuation and apostrophes', () {
    expect(normalizeLyrics("Don't Stop Me Now!"), 'dont stop me now');
    expect(normalizeLyrics('DONT   stop-me'), 'dont stop me');
  });

  test('finds lyrics with punctuation, case and small typos', () async {
    final container = _container();
    addTearDown(container.dispose);
    final controller = container.read(lyricsSearchProvider.notifier);
    controller.indexTrackLyrics(
      _track('a', 'Always'),
      _lyrics("I will always love you, and I don't stop"),
    );
    controller.indexTrackLyrics(
      _track('b', 'Other'),
      _lyrics('Completely different words'),
    );

    await controller.search('DONT STOP');
    expect(
      container.read(lyricsSearchProvider).matches.map((m) => m.track.id),
      ['a'],
    );

    await controller.search('alwys love');
    expect(
      container.read(lyricsSearchProvider).matches.map((m) => m.track.id),
      ['a'],
    );

    await controller.search('different');
    expect(
      container.read(lyricsSearchProvider).matches.map((m) => m.track.id),
      ['b'],
    );

    // Different order is not a match.
    await controller.search('love always');
    expect(container.read(lyricsSearchProvider).matches, isEmpty);

    // A single word must be a whole word, not part of another word.
    controller.indexTrackLyrics(
      _track('c', 'Glove'),
      _lyrics('A glove on the floor'),
    );
    await controller.search('love');
    expect(
      container.read(lyricsSearchProvider).matches.map((m) => m.track.id),
      isNot(contains('c')),
    );
  });

  test(
    'finds phrases that wrap across lines and returns every match',
    () async {
      final container = _container();
      addTearDown(container.dispose);
      final controller = container.read(lyricsSearchProvider.notifier);
      controller.indexTrackLyrics(
        _track('wrap', 'Wrapped line'),
        LyricsDocument(
          lines: [
            LyricLine(
              startTime: Duration.zero,
              endTime: const Duration(seconds: 2),
              rawText: 'I will always',
              words: const [],
            ),
            LyricLine(
              startTime: const Duration(seconds: 2),
              endTime: const Duration(seconds: 4),
              rawText: 'love you',
              words: const [],
            ),
          ],
        ),
      );
      await controller.search('always love');
      expect(
        container.read(lyricsSearchProvider).matches.map((m) => m.track.id),
        contains('wrap'),
      );

      // Results are not cut off at 25 songs.
      for (var i = 0; i < 30; i++) {
        controller.indexTrackLyrics(
          _track('z$i', 'Zebra $i'),
          _lyrics('zebra'),
        );
      }
      await controller.search('zebra');
      expect(container.read(lyricsSearchProvider).matches.length, 30);
    },
  );

  test('adds web lyric results after the local ones', () async {
    final container = _container(webSearch: _FakeWebSearch());
    addTearDown(container.dispose);
    final controller = container.read(lyricsSearchProvider.notifier);
    await controller.search('some words');
    await Future<void>.delayed(const Duration(milliseconds: 800));
    final state = container.read(lyricsSearchProvider);
    expect(state.matches, hasLength(1));
    expect(state.matches.single.isWeb, isTrue);
    expect(state.matches.single.track.title, 'Web Song');
    expect(state.matches.single.line, 'A line found on the web');
  });
}
