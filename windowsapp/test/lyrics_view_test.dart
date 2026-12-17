import 'dart:io';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/application/lyrics_controller.dart';
import 'package:ascent_core/data/datasources/netease_lyrics_service.dart';
import 'package:ascent_core/data/repositories/unified_music_repository.dart';
import 'package:ascent_music/presentation/windows_shell/widgets/word_synced_lyric_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

class _FixedLyrics extends LyricsController {
  _FixedLyrics(LyricsState s) : super(UnifiedMusicRepository()) {
    state = s;
  }
}

void main() {
  setUpAll(() {
    final dll = ['Debug', 'Release', 'Profile']
        .map((c) => File('build/windows/x64/runner/$c/libmpv-2.dll'))
        .firstWhere((f) => f.existsSync(), orElse: () => File('libmpv-2.dll'));
    if (dll.existsSync()) MediaKit.ensureInitialized(libmpv: dll.absolute.path);
  });

  testWidgets(
    'renders word-synced lyrics, interludes and seeks without errors',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final doc = NeteaseLyricsService.parseYrc('''
[1000,2000](1000,500,0)Hello (1500,500,0)there (2000,1000,0)world
[10000,2000](10000,1000,0)After (11000,1000,0)a (12000,1000,0)gap
[13000,2000](13000,1000,0)Last (14000,1000,0)line
''');
      final container = ProviderContainer(
        overrides: [
          lyricsControllerProvider.overrideWith(
            (ref) => _FixedLyrics(LyricsState(document: doc)),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: WordSyncedLyricWidget(isFullscreenMode: true, fontSize: 28),
            ),
          ),
        ),
      );

      final player = container.read(audioPlayerProvider.notifier);
      for (final ms in [0, 1700, 2500, 5000, 10500, 14500, 1200]) {
        // ignore: invalid_use_of_protected_member
        player.state = player.state.copyWith(
          position: Duration(milliseconds: ms),
        );
        await tester.pump(const Duration(milliseconds: 700));
        if (ms == 2500) {
          await tester.pump(const Duration(milliseconds: 40));
          expect(
            find.text('world'),
            findsNWidgets(4),
            reason: 'held words keep their base, fill, satin trail and core',
          );
        }
        expect(tester.takeException(), isNull, reason: 'at ${ms}ms');
      }
      await tester.pump(const Duration(milliseconds: 40));
      expect(find.text('there'), findsOneWidget);
      expect(
        find.text('Hello'),
        findsNWidgets(4),
        reason: 'a transitioning word keeps every liquid-light layer',
      );
      expect(
        find.text('Hello there world'),
        findsNothing,
        reason: 'active line should render per word',
      );
    },
  );

  testWidgets('stops drawing frames while paused and nothing moves', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final doc = NeteaseLyricsService.parseYrc('''
[1000,2000](1000,500,0)Hello (1500,500,0)there (2000,1000,0)world
[4000,2000](4000,1000,0)Second (5000,1000,0)line
''');
    final container = ProviderContainer(
      overrides: [
        lyricsControllerProvider.overrideWith(
          (ref) => _FixedLyrics(LyricsState(document: doc)),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: WordSyncedLyricWidget(isFullscreenMode: false, fontSize: 24),
          ),
        ),
      ),
    );
    // (Line motion runs on the wall clock, so let real time pass)
    Future<void> settle() async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1500)),
      );
      // ...and fake time, for the lines' fade and scale
      await tester.pump(const Duration(seconds: 1));
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    await settle();
    expect(
      tester.binding.hasScheduledFrame,
      isFalse,
      reason: 'paused and settled: no frames',
    );

    // A seek while paused animates the lines, then goes quiet again
    final player = container.read(audioPlayerProvider.notifier);
    // ignore: invalid_use_of_protected_member
    player.state = player.state.copyWith(
      position: const Duration(milliseconds: 4500),
    );
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isTrue);
    await settle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets(
    'opening mid-song shows the current line on screen, and seeks follow',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      // 60 lines, one every 3 seconds
      final yrc = [
        for (var i = 0; i < 60; i++)
          '[${i * 3000},2500](${i * 3000},1200,0)Line (${i * 3000 + 1200},1300,0)number$i',
      ].join('\n');
      final doc = NeteaseLyricsService.parseYrc(yrc);
      final container = ProviderContainer(
        overrides: [
          lyricsControllerProvider.overrideWith(
            (ref) => _FixedLyrics(LyricsState(document: doc)),
          ),
        ],
      );
      addTearDown(container.dispose);

      final player = container.read(audioPlayerProvider.notifier);
      // ignore: invalid_use_of_protected_member
      player.state = player.state.copyWith(
        position: const Duration(milliseconds: 45 * 3000 + 500),
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: WordSyncedLyricWidget(isFullscreenMode: true, fontSize: 28),
            ),
          ),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      double yOf(String text) => tester.getTopLeft(find.text(text)).dy;
      expect(
        yOf('number45'),
        inInclusiveRange(200, 600),
        reason: 'current line should sit near the focus point',
      );

      final beforeSeek = yOf('number5');
      // ignore: invalid_use_of_protected_member
      player.state = player.state.copyWith(
        position: const Duration(milliseconds: 5 * 3000 + 500),
      );
      await tester.pump();
      await tester.pump();
      final firstSeekFrame = yOf('number5');
      expect(
        firstSeekFrame,
        closeTo(beforeSeek, 1),
        reason: 'a distant lyric should start gliding instead of popping',
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 900)),
      );
      await tester.pump();
      expect(
        yOf('number5'),
        inInclusiveRange(200, 600),
        reason: 'seeking back should bring that line into view',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('moving to the next line glides lines up without bouncing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final yrc = [
      for (var i = 0; i < 30; i++)
        '[${i * 3000},2900](${i * 3000},1200,0)Line (${i * 3000 + 1200},1700,0)number$i',
    ].join('\n');
    final doc = NeteaseLyricsService.parseYrc(yrc);
    final container = ProviderContainer(
      overrides: [
        lyricsControllerProvider.overrideWith(
          (ref) => _FixedLyrics(LyricsState(document: doc)),
        ),
      ],
    );
    addTearDown(container.dispose);
    final player = container.read(audioPlayerProvider.notifier);
    // ignore: invalid_use_of_protected_member
    player.state = player.state.copyWith(
      position: const Duration(milliseconds: 10 * 3000 + 500),
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(
            body: WordSyncedLyricWidget(isFullscreenMode: true, fontSize: 28),
          ),
        ),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    // ignore: invalid_use_of_protected_member
    player.state = player.state.copyWith(
      position: const Duration(milliseconds: 11 * 3000 + 100),
    );
    final ys = <double>[];
    for (var i = 0; i < 70; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      ys.add(tester.getTopLeft(find.text('number14')).dy);
    }
    for (var i = 1; i < ys.length; i++) {
      expect(
        ys[i],
        lessThanOrEqualTo(ys[i - 1] + 0.5),
        reason: 'frame $i moved down: ${ys[i - 1]} -> ${ys[i]}',
      );
    }
    expect(
      ys.first - ys.last,
      greaterThan(20),
      reason: 'lines should have moved up',
    );
  });
}
