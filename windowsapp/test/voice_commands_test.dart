import 'dart:convert';
import 'dart:io';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_core/data/repositories/unified_music_repository.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:ascent_core/domain/models/playlist.dart';
import 'package:ascent_core/presentation/ui.dart';
import 'package:ascent_music/application/voice_action.dart';
import 'package:ascent_music/application/voice_commands_controller.dart';
import 'package:ascent_music/core/platform/voice_recognizer.dart';
import 'package:ascent_music/presentation/windows_shell/widgets/voice_command_dialog.dart';
import 'package:ascent_music/presentation/windows_shell/widgets/voice_commands_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart' show MediaKit;
import 'package:shared_preferences/shared_preferences.dart';

MusicTrack _song(String id) => MusicTrack(
  id: id,
  title: 'Song $id',
  artist: 'Artist',
  album: 'Album',
  streamUrl: '',
  duration: const Duration(minutes: 3),
  source: TrackSource.deezerPreview,
);

class _FakeRecognizer extends VoiceRecognizer {
  Map<String, String>? listeningFor;
  String microphone = '';

  @override
  Future<void> start(
    Map<String, String> phrases, {
    String microphone = '',
    String recognizer = '',
  }) async {
    listeningFor = phrases;
    this.microphone = microphone;
    onStatus?.call(VoiceStatus.listening, true);
  }

  @override
  Future<void> stop() async {
    listeningFor = null;
    onStatus?.call(VoiceStatus.off, false);
  }

  @override
  Future<({List<VoiceOption> microphones, List<VoiceOption> recognizers})>
  options() async => (
    microphones: [(id: 'usb', name: 'USB microphone')],
    recognizers: [(id: 'en', name: 'English (United States)')],
  );
}

class _FakePlayer extends AudioPlayerController {
  _FakePlayer(super.ref);

  final played = <({String id, List<String> queue, String? source})>[];
  final calls = <String>[];

  void at(Duration position, {double volume = 0.5}) => state = state.copyWith(
    position: position,
    duration: const Duration(minutes: 3),
    volume: volume,
    isPlaying: false, // so the position stands still
  );

  @override
  Future<void> seek(Duration position) async {
    calls.add('seek ${position.inSeconds}');
    state = state.copyWith(position: position);
  }

  @override
  Future<void> pause() async => calls.add('pause');
  @override
  Future<void> play() async => calls.add('play');
  @override
  Future<void> next() async => calls.add('next');
  @override
  Future<void> previous() async =>
      calls.add('previous from ${state.position.inSeconds}');

  @override
  Future<void> playTrack(
    MusicTrack track, {
    List<MusicTrack>? newQueue,
    Duration startAt = Duration.zero,
    String? source,
    bool fromCrossfade = false,
    bool isRetry = false,
    bool autoPlay = true,
    bool fromListenAlong = false,
  }) async {
    played.add((
      id: track.id,
      queue: [for (final t in newQueue!) t.id],
      source: source,
    ));
    state = state.copyWith(
      currentTrack: track,
      queue: newQueue,
      source: source,
      clearSource: source == null,
      isPlaying: true,
    );
  }
}

class _FakeLibrary extends LibraryController {
  _FakeLibrary(super.repo);

  @override
  Future<void> init() async {
    state = LibraryState(
      likedTracks: [_song('a'), _song('b')],
      playlists: [
        Playlist(
          id: 'gym',
          name: 'Gym',
          createdAt: DateTime(2026),
          tracks: [_song('c'), _song('d')],
        ),
      ],
      isLibraryLoaded: true,
    );
  }
}

void main() {
  final libmpv =
      '${Directory.current.path}/build/windows/x64/runner/Release/libmpv-2.dll';
  final hasMpv = File(libmpv).existsSync();

  late _FakeRecognizer recognizer;
  late _FakePlayer player;
  late ProviderContainer container;

  ProviderContainer open() {
    recognizer = _FakeRecognizer();
    return ProviderContainer(
      overrides: [
        voiceRecognizerProvider.overrideWithValue(recognizer),
        audioPlayerProvider.overrideWith((ref) => player = _FakePlayer(ref)),
        libraryControllerProvider.overrideWith(
          (ref) => _FakeLibrary(ref.read(musicRepositoryProvider)),
        ),
      ],
    )..read(audioPlayerProvider);
  }

  // The real player part keeps loading its session for a moment
  Future<void> close() async {
    await Future<void>.delayed(const Duration(milliseconds: 500));
    container.dispose();
  }

  VoiceCommandsController controller() =>
      container.read(voiceCommandsProvider.notifier);
  VoiceCommandsState state() => container.read(voiceCommandsProvider);

  setUpAll(() {
    if (hasMpv) MediaKit.ensureInitialized(libmpv: libmpv);
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    if (!hasMpv) return;
    container = open();
    addTearDown(close);
  });

  test('plays the song with its playlist when the phrase is heard', () async {
    await controller().setEnabled(true);
    expect(recognizer.listeningFor, isNull); // nothing to listen for yet
    await controller().saveCommand(
      phrase: 'Gym time!',
      songs: [_song('d')],
      playlistId: 'gym',
    );
    final id = state().commands.single.id;
    expect(recognizer.listeningFor, {id: 'Gym time'});

    recognizer.onHeard!(id, 0.3);
    expect(state().lastHeard, isNull);
    recognizer.onHeard!(id, 0.7);
    expect(state().lastHeard!.outcome, VoiceOutcome.unsure);
    expect(player.played, isEmpty);

    recognizer.onHeard!(id, 0.93);
    expect(state().lastHeard!.outcome, VoiceOutcome.played);
    expect(player.played.single.id, 'd');
    expect(player.played.single.queue, ['c', 'd']);
    expect(player.played.single.source, 'playlist:gym');
  }, skip: !hasMpv);

  test('does not restart the song that is already playing', () async {
    await controller().setEnabled(true);
    await controller().saveCommand(phrase: 'party time', songs: [_song('a')]);
    await player.playTrack(_song('a'), newQueue: [_song('a')]);
    recognizer.onHeard!(state().commands.single.id, 0.95);
    expect(player.played, hasLength(1));
    expect(state().lastHeard!.outcome, VoiceOutcome.alreadyPlaying);
  }, skip: !hasMpv);

  test('plays only the song when asked to, or when it was removed', () async {
    await controller().setEnabled(true);
    await controller().setContinuePlaylist(false);
    await controller().saveCommand(phrase: 'party time', songs: [_song('b')]);
    recognizer.onHeard!(state().commands.single.id, 0.95);
    expect(player.played.single.queue, ['b']);
    expect(player.played.single.source, isNull);

    await controller().setContinuePlaylist(true);
    await controller().saveCommand(
      phrase: 'old song',
      songs: [_song('gone')],
      playlistId: 'deleted',
    );
    await Future<void>.delayed(const Duration(milliseconds: 2100));
    recognizer.onHeard!(state().commands.last.id, 0.95);
    expect(player.played.last.queue, ['gone']);
  }, skip: !hasMpv);

  test('closes the microphone when off or without commands', () async {
    await controller().setEnabled(true);
    await controller().saveCommand(phrase: 'party time', songs: [_song('a')]);
    final id = state().commands.single.id;
    await controller().setCommandEnabled(id, false);
    expect(recognizer.listeningFor, isNull);
    await controller().setCommandEnabled(id, true);
    expect(recognizer.listeningFor, isNotNull);
    await controller().setEnabled(false);
    expect(recognizer.listeningFor, isNull);
    recognizer.onHeard!(id, 0.95); // was still on its way
    expect(player.played, isEmpty);
    await controller().setEnabled(true);
    await controller().deleteCommand(id);
    expect(recognizer.listeningFor, isNull);
  }, skip: !hasMpv);

  test('remembers everything after a restart', () async {
    await controller().setEnabled(true);
    await controller().setMicrophone('usb');
    await controller().setSensitivity(VoiceSensitivity.strict);
    await controller().setContinuePlaylist(false);
    await controller().saveCommand(
      phrase: 'gym time',
      songs: [_song('c')],
      playlistId: 'gym',
    );
    await close();
    container = open();
    controller();
    await pumpEventQueue();
    expect(recognizer.listeningFor!.values, ['gym time']);
    expect(recognizer.microphone, 'usb');
    expect(state().sensitivity, VoiceSensitivity.strict);
    expect(state().continuePlaylist, isFalse);
    expect(state().commands.single.playlistId, 'gym');
    expect(state().commands.single.songs.single.title, 'Song c');
  }, skip: !hasMpv);

  test('checks phrases', () async {
    await controller().saveCommand(phrase: 'Party time', songs: [_song('a')]);
    final id = state().commands.single.id;
    expect(controller().phraseProblem('  ?! '), isNotNull);
    expect(controller().phraseProblem('go'), isNotNull);
    expect(controller().phraseProblem('party, time!'), isNotNull);
    expect(controller().phraseProblem('party, time!', id: id), isNull);
    expect(controller().phraseProblem("Don't stop"), isNull);
    expect(
      VoiceCommandsController.cleanPhrase('Zażółć — 24/7!'),
      'Zażółć 24 7',
    );
  }, skip: !hasMpv);

  test('plays several songs in the chosen order', () async {
    await controller().setEnabled(true);
    await controller().saveCommand(
      phrase: 'gym time',
      songs: [_song('d'), _song('a'), _song('c')],
      playlistId: 'gym',
    );
    recognizer.onHeard!(state().commands.single.id, 0.95);
    expect(player.played.single.id, 'd');
    expect(player.played.single.queue, ['d', 'a', 'c']);
    expect(player.played.single.source, isNull);
    expect(container.read(audioPlayerProvider).isShuffle, isFalse);
  }, skip: !hasMpv);

  test('plays a whole playlist or Liked songs, shuffled if asked', () async {
    await controller().setEnabled(true);
    await controller().saveCommand(phrase: 'gym time', playlistId: 'gym');
    recognizer.onHeard!(state().commands.single.id, 0.95);
    expect(player.played.single.id, 'c');
    expect(player.played.single.queue, ['c', 'd']);
    expect(player.played.single.source, 'playlist:gym');

    await controller().saveCommand(phrase: 'my favorites', shuffle: true);
    await Future<void>.delayed(const Duration(milliseconds: 2100));
    recognizer.onHeard!(state().commands.last.id, 0.95);
    expect(player.played.last.queue, ['a', 'b']);
    expect(player.played.last.source, 'liked');
    expect(container.read(audioPlayerProvider).isShuffle, isTrue);
  }, skip: !hasMpv);

  test('starts the playlist over, unless it only just started', () async {
    await controller().setEnabled(true);
    await controller().saveCommand(phrase: 'gym time', playlistId: 'gym');
    final id = state().commands.single.id;
    final gym = [_song('c'), _song('d')];
    await player.playTrack(gym[0], newQueue: gym, source: 'playlist:gym');
    recognizer.onHeard!(id, 0.95);
    expect(state().lastHeard!.outcome, VoiceOutcome.alreadyPlaying);
    await player.playTrack(gym[1], newQueue: gym, source: 'playlist:gym');
    recognizer.onHeard!(id, 0.95);
    expect(state().lastHeard!.outcome, VoiceOutcome.played);
    expect(player.played.last.id, 'c');
  }, skip: !hasMpv);

  test('says so when the playlist is gone', () async {
    await controller().setEnabled(true);
    await controller().saveCommand(phrase: 'gym time', playlistId: 'deleted');
    recognizer.onHeard!(state().commands.single.id, 0.95);
    expect(player.played, isEmpty);
    expect(state().lastHeard!.outcome, VoiceOutcome.nothingToPlay);
  }, skip: !hasMpv);

  group('playback controls', () {
    Future<VoiceOutcome> say(VoiceAction action, [int amount = 0]) async {
      await controller().setEnabled(true);
      await controller().saveCommand(
        phrase: 'do ${action.label} $amount',
        action: action,
        amount: amount,
      );
      recognizer.onHeard!(state().commands.last.id, 0.95);
      await pumpEventQueue();
      return state().lastHeard!.outcome;
    }

    Future<void> start() async {
      // The saved session is read first, or it would replace these values
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await player.playTrack(_song('c'), newQueue: [_song('c'), _song('d')]);
    }

    test('skip and go back by the chosen time', () async {
      await start();
      player.at(const Duration(seconds: 60));
      expect(await say(VoiceAction.forward, 5), VoiceOutcome.done);
      expect(await say(VoiceAction.back, 10), VoiceOutcome.done);
      expect(player.calls, ['seek 65', 'seek 55']);

      player.calls.clear();
      player.at(const Duration(seconds: 3));
      await say(VoiceAction.back, 5);
      player.at(const Duration(seconds: 178));
      await say(VoiceAction.forward, 6);
      expect(player.calls, ['seek 0', 'next']);
    }, skip: !hasMpv);

    test('pause, play, next, previous and start over', () async {
      await start();
      player.at(const Duration(seconds: 60));
      await say(VoiceAction.pause);
      await say(VoiceAction.resume);
      await say(VoiceAction.next);
      await say(VoiceAction.previous);
      player.at(const Duration(seconds: 60));
      await say(VoiceAction.restart);
      expect(player.calls, [
        'pause',
        'play',
        'next',
        'seek 0',
        'previous from 0',
        'seek 0',
      ]);
    }, skip: !hasMpv);

    test('volume', () async {
      await start();
      double volume() => container.read(audioPlayerProvider).volume;
      player.at(Duration.zero, volume: 0.5);
      // No waiting needed between commands
      await say(VoiceAction.volumeUp, 10);
      await say(VoiceAction.volumeUp, 10);
      expect(volume(), closeTo(0.7, 1e-9));
      await say(VoiceAction.volumeDown, 20);
      expect(volume(), closeTo(0.5, 1e-9));
      await say(VoiceAction.volumeSet, 35);
      expect(volume(), closeTo(0.35, 1e-9));
      await say(VoiceAction.mute);
      expect(volume(), 0);
      await say(VoiceAction.unmute);
      expect(volume(), closeTo(0.35, 1e-9));
      await say(VoiceAction.volumeDown, 80);
      expect(volume(), 0);
    }, skip: !hasMpv);

    test('like, repeat, shuffle, speed and sleep timer', () async {
      await start();
      AudioPlayerState now() => container.read(audioPlayerProvider);
      await say(VoiceAction.repeatSong);
      expect(now().repeatMode, PlaybackRepeatMode.one);
      await say(VoiceAction.repeatOff);
      expect(now().repeatMode, PlaybackRepeatMode.off);
      await say(VoiceAction.shuffle);
      expect(now().isShuffle, isTrue);
      await say(VoiceAction.faster, 25);
      expect(now().speed, 1.25);
      await say(VoiceAction.normalSpeed);
      expect(now().speed, 1);
      await say(VoiceAction.sleepTimer, 30);
      expect(
        now().sleepAt!.difference(DateTime.now()).inMinutes,
        inInclusiveRange(29, 30),
      );
      player.setSleepTimer(null);
      // Saying it twice doesn't take the like away again
      await player.playTrack(_song('a'), newQueue: [_song('a')]);
      await say(VoiceAction.like);
      final liked = container.read(libraryControllerProvider).likedTracks;
      expect(liked.map((t) => t.id), ['a', 'b']);
    }, skip: !hasMpv);

    test('says so when nothing is playing', () async {
      expect(await say(VoiceAction.forward, 5), VoiceOutcome.nothingPlaying);
      expect(player.calls, isEmpty);
    }, skip: !hasMpv);

    test('adds the usual controls once, and remembers them', () async {
      await controller().setEnabled(true);
      await controller().saveCommand(phrase: 'next song!', playlistId: 'gym');
      await controller().addStarters();
      await controller().addStarters();
      final actions = [
        for (final c in state().commands)
          if (c.action != null) c.action!,
      ];
      expect(actions, [
        for (final a in VoiceAction.starters)
          if (a != VoiceAction.next) a, // its phrase was taken
      ]);
      await close();
      container = open();
      controller();
      await pumpEventQueue();
      final back = state().commands.firstWhere(
        (c) => c.action == VoiceAction.back,
      );
      expect(back.amount, 5);
      expect(back.phrase, 'Go back 5 seconds');
      expect(back.isPlaylist, isFalse);
    }, skip: !hasMpv);
  });

  test('keeps commands saved by the first version', () async {
    await close();
    SharedPreferences.setMockInitialValues({
      'ascent_voice_commands_v1': jsonEncode({
        'enabled': true,
        'commands': [
          {
            'id': 'x',
            'phrase': 'old one',
            'track': _song('c').toJson(),
            'playlistId': 'gym',
            'enabled': true,
          },
        ],
      }),
    });
    container = open();
    controller();
    await pumpEventQueue();
    expect(state().commands.single.songs.single.id, 'c');
    recognizer.onHeard!('x', 0.95);
    expect(player.played.single.queue, ['c', 'd']);
  }, skip: !hasMpv);

  group('in settings', () {
    Future<void> openDialog(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1360, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: VoiceCommandsSettings()),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('Add command'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'Gym time');
    }

    Future<void> save(WidgetTester tester) async {
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
    }

    Future<void> finish(WidgetTester tester) async {
      expect(find.byType(VoiceCommandDialog), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 3)); // the sync timer
    }

    testWidgets('a queue of songs, reordered', (tester) async {
      await openDialog(tester);
      await save(tester);
      expect(find.text('Pick at least one song.'), findsOneWidget);
      for (final id in ['a', 'c', 'd']) {
        await tester.tap(find.text('Song $id').first);
        await tester.pump();
      }
      expect(find.text('Queue · 3 songs'), findsOneWidget);
      // Drag the first song to the end, then take out the middle one
      final drag = await tester.startGesture(
        tester.getCenter(find.text('Song a').last),
      );
      for (var i = 0; i < 12; i++) {
        await drag.moveBy(const Offset(0, 10));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await drag.up();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Remove').at(1));
      await tester.pumpAndSettle();
      await save(tester);
      expect(state().commands.single.songs.map((t) => t.id), ['c', 'a']);
      expect(find.text('2 songs · Song c, Song a'), findsOneWidget);
      await finish(tester);
    }, skip: !hasMpv);

    testWidgets('a whole playlist', (tester) async {
      await openDialog(tester);
      await tester.tap(find.text('Play a playlist or Liked songs'));
      await tester.pump();
      await save(tester);
      expect(find.text('Pick the playlist to play.'), findsOneWidget);
      await tester.tap(find.text('Gym'));
      await tester.pump();
      await tester.tap(
        find.descendant(
          of: find.byType(VoiceCommandDialog),
          matching: find.byType(Switch),
        ),
      );
      await tester.pump();
      await save(tester);
      final command = state().commands.single;
      expect(command.isPlaylist, isTrue);
      expect(command.playlistId, 'gym');
      expect(command.shuffle, isTrue);
      expect(find.text('Gym · 2 songs'), findsOneWidget);

      // Editing starts from what was saved
      await tester.tap(find.byTooltip('Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Liked songs'));
      await tester.pump();
      await save(tester);
      expect(state().commands.single.isPlaylist, isTrue);
      expect(state().commands.single.playlistId, isNull);
      expect(find.text('Liked songs · 2 songs'), findsOneWidget);
      await finish(tester);
    }, skip: !hasMpv);

    testWidgets('a playback control with its own amount', (tester) async {
      await openDialog(tester);
      final phrase = find.byType(TextField).first;
      await tester.enterText(phrase, '');
      await tester.tap(find.text('Control playback'));
      await tester.pump();
      await tester.tap(find.text('Skip forward'));
      await tester.pump();
      expect(find.text('Skip 5 seconds'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, '0');
      await tester.pump();
      await save(tester);
      expect(find.text('Pick a number from 1 to 600.'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, '12');
      await tester.pump();
      expect(find.text('Skip 12 seconds'), findsOneWidget);
      // An own phrase stays when the amount changes
      await tester.enterText(phrase, 'jump');
      await tester.pump();
      expect(find.textContaining('Single words'), findsOneWidget);
      await tester.enterText(phrase, 'jump ahead');
      await tester.tap(find.text('30'));
      await tester.pump();
      await save(tester);
      final command = state().commands.single;
      expect(command.phrase, 'jump ahead');
      expect(command.action, VoiceAction.forward);
      expect(command.amount, 30);
      expect(find.text('Skip forward · 30 seconds'), findsOneWidget);

      // It can become something else later
      await tester.tap(find.byTooltip('Edit'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Play a playlist or Liked songs'));
      await tester.pump();
      await tester.tap(find.text('Gym'));
      await tester.pump();
      await save(tester);
      expect(state().commands.single.action, isNull);
      expect(state().commands.single.playlistId, 'gym');
      await finish(tester);
    }, skip: !hasMpv);

    testWidgets('one song, found by searching', (tester) async {
      await openDialog(tester);
      await tester.enterText(find.byType(TextField).last, 'song d');
      await tester.pump();
      expect(find.text('Song a'), findsNothing);
      await tester.tap(find.text('Song d'));
      await tester.pump();
      await save(tester);
      expect(state().commands.single.playlistId, 'gym');
      expect(find.text('Song d · Artist · Gym'), findsOneWidget);
      expect(find.byType(Artwork), findsOneWidget);
      await finish(tester);
    }, skip: !hasMpv);
  });
}
