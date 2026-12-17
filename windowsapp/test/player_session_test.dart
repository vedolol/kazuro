import 'dart:convert';
import 'dart:io';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

MusicTrack _t(String id, String title) => MusicTrack(
  id: id,
  title: title,
  artist: 'Artist',
  album: 'Album',
  streamUrl: 'http://x',
  duration: const Duration(minutes: 3),
  source: TrackSource.deezerPreview,
);

Future<void> _settle(ProviderContainer c) async {
  for (var i = 0; i < 20 && c.read(audioPlayerProvider).volume == 0; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  await Future<void>.delayed(const Duration(milliseconds: 300));
}

void main() {
  setUpAll(() {
    final dll = ['Release', 'Debug', 'Profile']
        .map((c) => File('build/windows/x64/runner/$c/libmpv-2.dll'))
        .firstWhere((f) => f.existsSync(), orElse: () => File('libmpv-2.dll'));
    MediaKit.ensureInitialized(libmpv: dll.absolute.path);
  });

  test('first run: volume 30%, nothing playing', () async {
    SharedPreferences.setMockInitialValues({});
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c.read(audioPlayerProvider);
    await _settle(c);
    expect(c.read(audioPlayerProvider).volume, closeTo(0.3, 0.001));
    expect(c.read(audioPlayerProvider).currentTrack, isNull);
  });

  test(
    'restores the last song paused where it was, and the saved volume',
    () async {
      final a = _t('deezer_1', 'First'), b = _t('deezer_2', 'Second');
      SharedPreferences.setMockInitialValues({
        'ascent_volume': 0.55,
        'ascent_last_session': jsonEncode({
          'track': b.toJson(),
          'positionMs': 73000,
          'queue': [a.toJson(), b.toJson()],
        }),
      });
      final c = ProviderContainer();
      addTearDown(c.dispose);
      c.read(audioPlayerProvider);
      await _settle(c);
      final s = c.read(audioPlayerProvider);
      expect(s.currentTrack?.title, 'Second');
      expect(s.isPlaying, isFalse);
      expect(s.position, const Duration(seconds: 73));
      expect(s.queue.map((t) => t.id), ['deezer_1', 'deezer_2']);
      expect(s.currentIndex, 1);
      expect(s.volume, closeTo(0.55, 0.001));

      // Seeking before playing moves where it will start
      await c
          .read(audioPlayerProvider.notifier)
          .seek(const Duration(seconds: 10));
      final prefs = await SharedPreferences.getInstance();
      expect(
        jsonDecode(prefs.getString('ascent_last_session')!)['positionMs'],
        10000,
      );
    },
  );

  test(
    'a restart after a GPU reset resumes; the flag is used only once',
    () async {
      final b = _t('deezer_2', 'Second');
      SharedPreferences.setMockInitialValues({
        'ascent_last_session': jsonEncode({
          'track': b.toJson(),
          'positionMs': 42000,
          'queue': [b.toJson()],
          'resume': true,
        }),
      });
      final c = ProviderContainer();
      addTearDown(c.dispose);
      c.read(audioPlayerProvider);
      await _settle(c);
      expect(c.read(audioPlayerProvider).currentTrack?.title, 'Second');
      final prefs = await SharedPreferences.getInstance();
      final saved = jsonDecode(prefs.getString('ascent_last_session')!) as Map;
      expect(
        saved.containsKey('resume'),
        isFalse,
        reason: 'a later normal launch stays paused',
      );
      expect(saved['positionMs'], 42000);
    },
  );

  test('saving for a restart while paused does not resume', () async {
    final b = _t('deezer_2', 'Second');
    SharedPreferences.setMockInitialValues({
      'ascent_last_session': jsonEncode({
        'track': b.toJson(),
        'positionMs': 5000,
        'queue': [b.toJson()],
      }),
    });
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final player = c.read(audioPlayerProvider.notifier);
    await _settle(c);
    await player.saveForRestart();
    final prefs = await SharedPreferences.getInstance();
    final saved = jsonDecode(prefs.getString('ascent_last_session')!) as Map;
    expect(saved.containsKey('resume'), isFalse);
    expect(saved['positionMs'], 5000);
  });

  test('saved stream links are only used while still valid', () async {
    String link(Duration fromNow) =>
        'https://rr1.googlevideo.com/videoplayback?expire=${DateTime.now().add(fromNow).millisecondsSinceEpoch ~/ 1000}&id=x';
    final fresh = _t(
      'deezer_1',
      'Fresh',
    ).copyWith(streamUrl: link(const Duration(hours: 5)));
    final stale = _t(
      'deezer_2',
      'Stale',
    ).copyWith(streamUrl: link(const Duration(minutes: 5)));
    SharedPreferences.setMockInitialValues({
      'ascent_stream_cache': jsonEncode({
        'deezer_1': fresh.toJson(),
        'deezer_2': stale.toJson(),
      }),
    });
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final player = c.read(audioPlayerProvider.notifier);
    await _settle(c);
    // ignore: invalid_use_of_protected_member
    expect(
      player.debugSavedStream(_t('deezer_1', 'Fresh'))?.streamUrl,
      fresh.streamUrl,
    );
    // ignore: invalid_use_of_protected_member
    expect(
      player.debugSavedStream(_t('deezer_2', 'Stale')),
      isNull,
      reason: 'expires in under 20 minutes',
    );
  });
}
