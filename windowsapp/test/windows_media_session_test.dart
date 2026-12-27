import 'dart:io';

import 'package:ascent_core/application/artist_credits.dart';
import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/data/datasources/deezer_credits_service.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:ascent_music/application/windows_media_session.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart' show MediaKit;
import 'package:shared_preferences/shared_preferences.dart';

class _FakeCredits extends DeezerCreditsService {
  @override
  Future<Map<String, List<SongArtist>>> artistsFor(List<String> ids) async => {
    '123': [
      (id: 1, name: 'Main Artist'),
      (id: 2, name: 'Featured Artist'),
    ],
  };
}

class _FakePlayer extends AudioPlayerController {
  _FakePlayer(super.ref);

  final calls = <String>[];

  void emit(AudioPlayerState next) => state = next;

  @override
  Future<void> play() async => calls.add('play');

  @override
  Future<void> pause() async => calls.add('pause');

  @override
  Future<void> next() async => calls.add('next');

  @override
  Future<void> previous() async => calls.add('previous');

  @override
  Future<void> seek(Duration position) async {
    calls.add('seek:${position.inMilliseconds}');
    state = state.copyWith(position: position);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final mpvDll = ['Release', 'Profile', 'Debug']
      .map((c) => File('build/windows/x64/runner/$c/libmpv-2.dll'))
      .firstWhere(
        (f) => f.existsSync(),
        orElse: () => File('libmpv-2.dll'),
      );
  final hasMpv = mpvDll.existsSync();
  setUpAll(() {
    if (hasMpv) MediaKit.ensureInitialized(libmpv: mpvDll.absolute.path);
  });

  const channel = MethodChannel('ascent.music/media_session');
  late List<MethodCall> sent;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    sent = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          sent.add(call);
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  Future<void> sendFromSystem(String method, Object? arguments) async {
    final data = const StandardMethodCodec().encodeMethodCall(
      MethodCall(method, arguments),
    );
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(channel.name, data, (_) {});
  }

  test('publishes track metadata, artist credits, title edits, and clears', () async {
    late _FakePlayer player;
    final container = ProviderContainer(
      overrides: [
        audioPlayerProvider.overrideWith((ref) => player = _FakePlayer(ref)),
        artistCreditsProvider.overrideWith(
          (ref) => ArtistCreditsController(service: _FakeCredits()),
        ),
      ],
    );
    addTearDown(container.dispose);

    container.read(windowsMediaSessionProvider);
    // Let AudioPlayerController._restore finish reading mock preferences first.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(sent, isEmpty);

    const track = MusicTrack(
      id: 'deezer_123',
      title: 'Midnight',
      artist: 'Main Artist',
      album: 'Night Drive',
      artUrl: 'https://example.com/cover.jpg',
      streamUrl: '',
      duration: Duration(minutes: 3),
      source: TrackSource.deezerPreview,
      extraMetadata: {'deezerArtistId': 1},
    );
    player.emit(
      const AudioPlayerState(
        currentTrack: track,
        queue: [track],
        currentIndex: 0,
        isPlaying: true,
        position: Duration(seconds: 12),
        duration: Duration(minutes: 3),
        speed: 1.25,
      ),
    );
    await Future<void>.delayed(Duration.zero);

    expect(sent, hasLength(1));
    expect(sent.last.method, 'update');
    expect(sent.last.arguments, {
      'title': 'Midnight',
      'artist': 'Main Artist',
      'album': 'Night Drive',
      'art': 'https://example.com/cover.jpg',
      'duration': 180000,
      'position': 12000,
      'playing': true,
      'canNext': false,
      'canPrevious': true,
      'speed': 1.25,
    });

    // Featured artist arrives asynchronously and updates SMTC metadata.
    await Future<void>.delayed(const Duration(milliseconds: 220));
    expect((sent.last.arguments as Map)['artist'], 'Main Artist, Featured Artist');

    // Editing title on the same track ID refreshes SMTC.
    final countBeforeTitleEdit = sent.length;
    player.emit(
      player.state.copyWith(
        currentTrack: track.copyWith(title: 'Midnight (Remix)'),
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(sent.length, greaterThan(countBeforeTitleEdit));
    expect((sent.last.arguments as Map)['title'], 'Midnight (Remix)');

    // Clearing currentTrack closes the SMTC session.
    player.emit(const AudioPlayerState());
    await Future<void>.delayed(Duration.zero);
    expect(sent.last.method, 'clear');
  }, skip: !hasMpv);

  test('routes system button presses and seeks back to the player', () async {
    late _FakePlayer player;
    final container = ProviderContainer(
      overrides: [
        audioPlayerProvider.overrideWith((ref) => player = _FakePlayer(ref)),
      ],
    );
    addTearDown(container.dispose);

    container.read(windowsMediaSessionProvider);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    player.emit(
      const AudioPlayerState(
        position: Duration(seconds: 5),
        duration: Duration(seconds: 30),
      ),
    );

    await sendFromSystem('button', 'play');
    await sendFromSystem('button', 'pause');
    await sendFromSystem('button', 'stop');
    await sendFromSystem('button', 'next');
    await sendFromSystem('button', 'previous');
    await sendFromSystem('button', 'rewind');
    await sendFromSystem('button', 'fastForward');
    await sendFromSystem('seek', 15000);
    await sendFromSystem('button', 'fastForward');
    await sendFromSystem('button', 'fastForward');

    expect(player.calls, [
      'play',
      'pause',
      'pause',
      'next',
      'previous',
      'seek:0',
      'seek:10000',
      'seek:15000',
      'seek:25000',
      'seek:30000',
    ]);
  }, skip: !hasMpv);

  test('normalizes remote and local cover paths', () {
    expect(
      WindowsMediaSession.normalizeArtwork('https://example.com/a.jpg'),
      'https://example.com/a.jpg',
    );
    expect(WindowsMediaSession.normalizeArtwork('   '), isNull);
    expect(WindowsMediaSession.normalizeArtwork(null), isNull);
    expect(
      WindowsMediaSession.normalizeArtwork(r'C:\Music\cover.jpg'),
      r'C:\Music\cover.jpg',
    );
    expect(
      WindowsMediaSession.normalizeArtwork('file:///C:/Music/cover.jpg'),
      r'C:\Music\cover.jpg',
    );
  });

  test('Windows runner keeps Kazuro identity and avoids windowsapp.lib', () {
    final resources = File('windows/runner/Runner.rc').readAsStringSync();
    final build = File('windows/runner/CMakeLists.txt').readAsStringSync();

    expect(resources, contains('VALUE "ProductName", "Kazuro"'));
    expect(resources, contains('VALUE "OriginalFilename", "kazuro.exe"'));
    expect(build, contains('"media_session.cpp"'));
    expect(build, contains('"runtimeobject.lib"'));
    expect(build, isNot(contains('"windowsapp.lib"')));
  });
}
