import 'package:flutter_test/flutter_test.dart';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/application/listening_stats.dart';
import 'package:ascent_core/application/update_controller.dart';
import 'package:ascent_core/data/datasources/youtube_audio_service.dart';

TrackListeningStat _stat(String id, int plays, int seconds, int day) =>
    TrackListeningStat(
      id: id,
      title: id,
      artist: 'A',
      artUrl: null,
      plays: plays,
      seconds: seconds,
      lastPlayed: DateTime(2026, 10, day),
    );

void main() {
  group('update versions', () {
    test('later dates and builds are newer', () {
      expect(UpdateController.isNewer('2026.10.23-2', '2026.10.23-1'), isTrue);
      expect(UpdateController.isNewer('2026.10.24-1', '2026.10.23-9'), isTrue);
      expect(UpdateController.isNewer('2026.11.1-1', '2026.10.30-3'), isTrue);
      expect(UpdateController.isNewer('v2026.10.23-10', '2026.10.23-9'), isTrue);
    });

    test('the same or older is not', () {
      expect(UpdateController.isNewer('2026.10.23-1', '2026.10.23-1'), isFalse);
      expect(UpdateController.isNewer('2026.10.22-5', '2026.10.23-1'), isFalse);
    });
  });

  group('listening stats from several devices', () {
    test('adding sums plays and keeps the latest play', () {
      final phone = ListeningStats(
        totalPlays: 3,
        totalSeconds: 300,
        tracks: {'a': _stat('a', 2, 200, 1), 'b': _stat('b', 1, 100, 5)},
      );
      final pc = ListeningStats(
        totalPlays: 4,
        totalSeconds: 50,
        tracks: {'a': _stat('a', 4, 50, 9)},
      );
      final all = phone + pc;
      expect(all.totalPlays, 7);
      expect(all.totalSeconds, 350);
      expect(all.tracks['a']!.plays, 6);
      expect(all.tracks['a']!.seconds, 250);
      expect(all.tracks['a']!.lastPlayed, DateTime(2026, 10, 9));
      expect(all.tracks['b']!.plays, 1);
    });

    test('top keeps totals and the most played songs', () {
      final stats = ListeningStats(
        totalPlays: 6,
        totalSeconds: 60,
        tracks: {
          'a': _stat('a', 1, 10, 1),
          'b': _stat('b', 3, 30, 1),
          'c': _stat('c', 2, 20, 1),
        },
        deviceName: 'My Phone',
        devicePlatform: 'android',
      );
      final top = stats.top(2);
      expect(top.totalPlays, 6);
      expect(top.tracks.keys.toSet(), {'b', 'c'});
      expect(top.deviceName, 'My Phone');
      expect(top.devicePlatform, 'android');
    });

    test('merges daily and hourly buckets across devices', () {
      final phoneHours = List<int>.filled(24, 0)..[23] = 120;
      final pcHours = List<int>.filled(24, 0)..[23] = 60..[14] = 300;
      final phone = ListeningStats(
        totalPlays: 2,
        totalSeconds: 120,
        tracks: {'a': _stat('a', 2, 120, 3)},
        dailySeconds: {'2026-12-02': 120},
        hourlySeconds: phoneHours,
        deviceName: 'Phone',
        devicePlatform: 'android',
      );
      final pc = ListeningStats(
        totalPlays: 3,
        totalSeconds: 360,
        tracks: {'b': _stat('b', 3, 360, 4)},
        dailySeconds: {'2026-12-02': 60, '2026-12-03': 300},
        hourlySeconds: pcHours,
        deviceName: 'PC',
        devicePlatform: 'windows',
      );
      final combined = phone + pc;
      expect(combined.dailySeconds['2026-12-02'], 180);
      expect(combined.dailySeconds['2026-12-03'], 300);
      expect(combined.hourlySeconds[23], 180);
      expect(combined.hourlySeconds[14], 300);
      expect(combined.timeOfDay.afternoonSeconds, 300);
      expect(combined.timeOfDay.nightSeconds, 180);
      expect(combined.timeOfDay.persona, 'Afternoon Listener');
      expect(
        combined.currentStreak(now: DateTime(2026, 12, 3)),
        2,
      );
      expect(combined.longestStreak, 2);
      expect(combined.peakDay?.seconds, 300);
    });

    test('sorts by time, tracks recent, and aggregates artist art', () {
      final stats = ListeningStats(
        totalPlays: 5,
        totalSeconds: 500,
        tracks: {
          'a': TrackListeningStat(
            id: 'a',
            title: 'Short',
            artist: 'Artist 1',
            artUrl: 'https://art/a.jpg',
            plays: 3,
            seconds: 100,
            lastPlayed: DateTime(2026, 12, 1),
          ),
          'b': TrackListeningStat(
            id: 'b',
            title: 'Long',
            artist: 'Artist 2',
            artUrl: 'https://art/b.jpg',
            plays: 2,
            seconds: 400,
            lastPlayed: DateTime(2026, 12, 3),
          ),
        },
      );
      expect(stats.topTracks.first.id, 'a');
      expect(stats.topTracksByTime.first.id, 'b');
      expect(stats.recentTracks.first.id, 'b');
      expect(stats.topArtists.first.name, 'Artist 1');
      expect(stats.topArtists.first.artUrl, 'https://art/a.jpg');
      expect(stats.topArtistsByTime.first.name, 'Artist 2');
    });
  });

  test('stream probes past the 1MB cutoff', () {
    expect(
      YoutubeAudioService.probeRangeStart(Uri.parse('https://x/?clen=9000000')),
      1200000,
    );
  });

  group('audioFilterChain', () {
    test('hard bass boost builds sculpted sub, kick, anti-mud, and air filters', () {
      final chain = AudioPlayerController.audioFilterChain(
        gains: const [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        bassBoost: 12,
      );
      expect(chain, contains('equalizer=f=45:t=q:w=0.9:g=9.5'));
      expect(chain, contains('equalizer=f=90:t=q:w=1.2:g=5.5'));
      expect(chain, contains('equalizer=f=240:t=q:w=1.3:g=-3.0'));
      expect(chain, contains('equalizer=f=4200:t=q:w=1.4:g=1.5'));
    });
  });
}
