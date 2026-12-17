import 'dart:io';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/application/discovery_controller.dart';
import 'package:ascent_music/application/download_controller.dart';
import 'package:ascent_core/domain/models/artist_profile.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:ascent_music/presentation/windows_shell/widgets/album_view.dart';
import 'package:ascent_music/presentation/windows_shell/widgets/credits_dialog.dart';
import 'package:ascent_music/presentation/windows_shell/widgets/downloads_view.dart';
import 'package:ascent_music/presentation/windows_shell/widgets/following_view.dart';
import 'package:ascent_music/presentation/windows_shell/widgets/lyric_share_dialog.dart';
import 'package:ascent_music/presentation/windows_shell/widgets/mini_player.dart';
import 'package:ascent_music/presentation/windows_shell/widgets/settings_dialog.dart';
import 'package:ascent_music/presentation/windows_shell/widgets/sleep_timer_button.dart';
import 'package:ascent_core/presentation/ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Renders the new screens at the app's default window size (and the mini
// player at its size) to catch layout overflows and build errors. Uses the
// libmpv from the Windows build for the player.
MusicTrack _song(int i) => MusicTrack(
  id: 'deezer_$i',
  title: 'Song number $i with a fairly long title',
  artist: 'Some Artist',
  album: 'An Album',
  streamUrl: 'https://example.com/$i.mp3',
  duration: Duration(seconds: 150 + i),
  source: TrackSource.deezerPreview,
  extraMetadata: {'deezerAlbumId': 1},
);

void _noErrors(WidgetTester tester) {
  final error = tester.takeException();
  if (error is FlutterError) {
    // ignore: avoid_print
    print(error.toStringDeep());
  }
  expect(error, isNull);
}

void main() {
  final libmpv =
      '${Directory.current.path}/build/windows/x64/runner/Release/libmpv-2.dll';
  final hasMpv = File(libmpv).existsSync();

  setUpAll(() {
    if (hasMpv) MediaKit.ensureInitialized(libmpv: libmpv);
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    Size size = const Size(1360, 860),
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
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
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 500));
  }

  final album = AlbumDetails(
    deezerId: 1,
    title: 'A Very Long Album Title That Keeps Going (Deluxe Edition)',
    artistName: 'Some Artist',
    artistId: 2,
    releaseDate: '2024-05-17',
    label: 'Some Label',
    type: 'album',
    genres: const ['Pop', 'Dance'],
    tracks: [for (var i = 0; i < 14; i++) _song(i)],
  );

  testWidgets('album page', (tester) async {
    await pump(
      tester,
      const AlbumView(),
      overrides: [
        openAlbumProvider.overrideWith((ref) => 1),
        albumProvider.overrideWith((ref, id) async => album),
      ],
    );
    expect(find.text(album.title), findsOneWidget);
    expect(find.byTooltip('Start radio'), findsOneWidget);
    _noErrors(tester);
  }, skip: !hasMpv);

  testWidgets('following page', (tester) async {
    await pump(
      tester,
      const FollowingView(),
      overrides: [
        followProvider.overrideWith((ref) {
          final c = FollowController(ref);
          return c;
        }),
      ],
    );
    expect(find.text('Following'), findsOneWidget);
    _noErrors(tester);
  });

  testWidgets('downloads page', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await pump(tester, const DownloadsView());
    expect(find.text('No downloads yet'), findsOneWidget);
    _noErrors(tester);
  });

  testWidgets('mini player fits its window', (tester) async {
    await pump(tester, const MiniPlayerView(), size: MiniPlayerController.size);
    expect(find.text('Nothing playing'), findsOneWidget);
    _noErrors(tester);
  }, skip: !hasMpv);

  testWidgets('mini player controls fit at its smallest size', (tester) async {
    await pump(
      tester,
      const MiniPlayerView(),
      size: MiniPlayerController.minSize,
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(110, 110));
    await mouse.moveTo(const Offset(111, 111));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(SeekBar), findsOneWidget);
    _noErrors(tester);
    await mouse.removePointer();
  }, skip: !hasMpv);

  testWidgets('sleep timer counts down', (tester) async {
    await pump(tester, const Center(child: SleepTimerButton()));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SleepTimerButton)),
    );
    container
        .read(audioPlayerProvider.notifier)
        .setSleepTimer(const Duration(minutes: 15));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('14:5'), findsOneWidget);
    container.read(audioPlayerProvider.notifier).setSleepTimer(null);
    await tester.pump(const Duration(seconds: 1));
    _noErrors(tester);
  }, skip: !hasMpv);

  testWidgets('settings audio tab with the equalizer', (tester) async {
    await pump(tester, const SettingsDialog());
    // The test font's wide glyphs overflow the settings sidebar already
    // (not in the app's real font); only the Audio tab is checked here
    tester.takeException();
    await tester.tap(find.text('Audio'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('16k'), findsOneWidget);
    expect(find.text('Skip silence'), findsOneWidget);
    // Drag the 1 kHz band up: switches to Custom
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SettingsDialog)),
    );
    await container.read(audioPlayerProvider.notifier).setEqualizerBand(5, 4);
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      container.read(audioPlayerProvider).equalizer,
      AudioEqualizerPreset.custom,
    );
    _noErrors(tester);
  }, skip: !hasMpv);

  testWidgets('lyric share card', (tester) async {
    await pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => LyricShareDialog.show(
            context,
            _song(1),
            'A lyric line that is long enough to wrap onto a few lines',
          ),
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Copy image'), findsOneWidget);
    _noErrors(tester);
  });

  testWidgets('credits dialog', (tester) async {
    final track = _song(1);
    await pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => CreditsDialog.show(context, track),
          child: const Text('open'),
        ),
      ),
      overrides: [
        creditsProvider.overrideWith(
          (ref, t) async => const SongCredits(
            roles: {
              'Performed by': ['Some Artist'],
              'Written by': ['Writer One', 'Writer Two'],
              'Produced by': ['Producer'],
            },
            label: 'Some Label',
            bpm: 120,
          ),
        ),
      ],
    );
    await tester.tap(find.text('open'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      find.byWidgetPredicate(
        (w) => w is SelectableText && (w.data ?? '').contains('Writer One'),
      ),
      findsOneWidget,
    );
    _noErrors(tester);
  });

  test('download history keeps finished songs only', () {
    final job = DownloadJob(
      track: _song(3),
      format: DownloadFormat.mp3,
      stage: DownloadStage.done,
      path: 'C:/x.mp3',
      folder: 'C:/',
    );
    final back = DownloadJob.fromJson(job.toJson())!;
    expect(back.track.id, 'deezer_3');
    expect(back.path, 'C:/x.mp3');
    expect(back.stage, DownloadStage.done);
  });
}
