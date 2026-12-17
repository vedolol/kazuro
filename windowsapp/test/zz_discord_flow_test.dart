import 'dart:io';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_music/application/discord_presence_controller.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('controller flow', () async {
    MediaKit.ensureInitialized(
      libmpv: File('build/windows/x64/runner/Release/libmpv-2.dll')
          .absolute
          .path,
    );
    SharedPreferences.setMockInitialValues({});
    final c = ProviderContainer();
    c.read(discordPresenceProvider);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    print(
      'initial: ${c.read(discordPresenceProvider).status} ${c.read(discordPresenceProvider).detail}',
    );
    final player = c.read(audioPlayerProvider.notifier);
    // ignore: invalid_use_of_protected_member
    player.state = player.state.copyWith(
      currentTrack: const MusicTrack(
        id: 'deezer_1',
        title: 'The Largest',
        artist: 'BigXthaPlug',
        album: 'The Largest',
        streamUrl: 'x',
        duration: Duration(seconds: 132),
        source: TrackSource.deezerPreview,
      ),
      isPlaying: true,
      position: const Duration(seconds: 18),
      duration: const Duration(seconds: 132),
    );
    for (var i = 0; i < 12; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final s = c.read(discordPresenceProvider);
      print('t=${i * 0.5}s ${s.status} ${s.detail ?? ""}');
      if (s.status == DiscordStatus.active) break;
    }
    c.dispose();
  }, timeout: const Timeout(Duration(minutes: 1)));
}
