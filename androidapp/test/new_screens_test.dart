import 'dart:io';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/application/discovery_controller.dart';
import 'package:ascent_core/domain/models/artist_profile.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:ascent_music/presentation/pages/following_page.dart';
import 'package:ascent_music/presentation/widgets/discovery_widgets.dart';
import 'package:ascent_music/presentation/widgets/playback_settings_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Renders the new phone screens at a phone's size to catch layout errors.
void main() {
  setUpAll(() {
    final dll = ['Release', 'Debug', 'Profile']
        .map(
          (c) => File('../windowsapp/build/windows/x64/runner/$c/libmpv-2.dll'),
        )
        .firstWhere((f) => f.existsSync(), orElse: () => File('libmpv-2.dll'));
    MediaKit.ensureInitialized(libmpv: dll.absolute.path);
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: overrides,
        child: MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(body: child),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }

  const track = MusicTrack(
    id: 'deezer_1',
    title: 'A song with a long enough title',
    artist: 'Some Artist',
    album: 'An Album',
    streamUrl: 'https://example.com/1.mp3',
    duration: Duration(minutes: 3),
    source: TrackSource.deezerPreview,
  );

  testWidgets('following page (empty)', (tester) async {
    await pump(tester, const FollowingPage());
    expect(find.text('Follow artists you love'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('new releases shelf', (tester) async {
    await pump(
      tester,
      const NewReleasesShelf(),
      overrides: [
        newReleasesProvider.overrideWith(
          (ref) async => [
            NewRelease(
              album: const ArtistAlbum(
                deezerId: 1,
                title: 'A New Album With A Long Title',
                type: 'album',
                releaseDate: '2026-10-01',
              ),
              artistName: 'Some Artist',
            ),
          ],
        ),
      ],
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('New releases for you'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings with the 10-band equalizer', (tester) async {
    await pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showPlaybackSettings(context),
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.dragUntilVisible(
      find.text('16k'),
      find.byType(ListView).last,
      const Offset(0, -200),
    );
    expect(find.text('16k'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sleep timer sheet and lyric share card', (tester) async {
    await pump(
      tester,
      Consumer(
        builder: (context, ref, _) => Column(
          children: [
            TextButton(
              onPressed: () => showSleepTimerSheet(context, ref),
              child: const Text('sleep'),
            ),
            TextButton(
              onPressed: () => showLyricShare(
                context,
                track,
                'A lyric line long enough to wrap onto a couple of lines',
              ),
              child: const Text('share'),
            ),
          ],
        ),
      ),
    );
    await tester.tap(find.text('sleep'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('30 minutes'));
    await tester.pump(const Duration(milliseconds: 500));
    final container = ProviderScope.containerOf(
      tester.element(find.text('sleep')),
    );
    expect(container.read(audioPlayerProvider).sleepAt, isNotNull);
    container.read(audioPlayerProvider.notifier).setSleepTimer(null);

    await tester.tap(find.text('share'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Share'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
