import 'package:flutter_test/flutter_test.dart';
import 'package:ascent_core/core/utils/elrc_word_parser.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:ascent_core/domain/models/playlist.dart';

void main() {
  group('Enhanced LRC & Word Interpolation Parser Tests', () {
    test('Parses enhanced LRC with inline word tags', () {
      const lrc = '''
[ti:Test Track]
[ar:Ascent Artist]
[00:01.00] <00:01.00> Hello <00:01.50> beautiful <00:02.20> world
[00:03.00] <00:03.00> Second <00:03.80> line
''';
      final doc = ElrcWordParser.parse(lrc);
      expect(doc.lines.length, 2);
      expect(doc.isEnhancedWordSynced, true);

      final line1 = doc.lines[0];
      expect(line1.rawText, 'Hello beautiful world');
      expect(line1.words.length, 3);
      expect(line1.words[0].text, 'Hello');
      expect(line1.words[0].startTime, const Duration(seconds: 1));
      expect(line1.words[0].endTime, const Duration(milliseconds: 1500));

      expect(line1.words[1].text, 'beautiful');
      expect(line1.words[1].startTime, const Duration(milliseconds: 1500));
      expect(line1.words[1].endTime, const Duration(milliseconds: 2200));
    });

    test(
      'Falls back cleanly to line-synced LRC without guessing word timestamps',
      () {
        const standardLrc = '''
[00:00.00] Short and longwordhere
[00:05.00] Next line follows
''';
        final doc = ElrcWordParser.parse(standardLrc);
        expect(doc.lines.length, 2);
        expect(doc.isEnhancedWordSynced, false);

        final line1 = doc.lines[0];
        expect(line1.rawText, 'Short and longwordhere');
        // When exact enhanced word timestamps are absent, do not guess fake word timestamps
        expect(line1.words.isEmpty, true);
        expect(line1.startTime, Duration.zero);
        expect(line1.endTime, const Duration(seconds: 5));
      },
    );

    test('Handles empty and invalid LRC gracefully', () {
      final doc = ElrcWordParser.parse('');
      expect(doc.lines.isEmpty, true);

      final invalidDoc = ElrcWordParser.parse(
        'Just plain text without timestamps',
      );
      expect(invalidDoc.lines.isEmpty, true);
    });
  });

  group('Domain Model Serialization Tests', () {
    test('MusicTrack toJson and fromJson roundtrip', () {
      const track = MusicTrack(
        id: 'audius_12345',
        title: 'Cyber Pulse',
        artist: 'Synthetic Wave',
        album: 'Future Echoes',
        artUrl: 'https://images.example.com/art.jpg',
        streamUrl: 'https://api.audius.co/v1/tracks/12345/stream',
        duration: Duration(minutes: 3, seconds: 25),
        source: TrackSource.audiusFull,
      );

      final json = track.toJson();
      final roundtrip = MusicTrack.fromJson(json);

      expect(roundtrip.id, track.id);
      expect(roundtrip.title, track.title);
      expect(roundtrip.artist, track.artist);
      expect(roundtrip.album, track.album);
      expect(roundtrip.streamUrl, track.streamUrl);
      expect(roundtrip.duration, track.duration);
      expect(roundtrip.source, track.source);

      // Verify streamFull source serialization
      final fullTrack = track.copyWith(source: TrackSource.streamFull);
      final fullRoundtrip = MusicTrack.fromJson(fullTrack.toJson());
      expect(fullRoundtrip.source, TrackSource.streamFull);
    });

    test('Playlist serialization roundtrip with tracks', () {
      final playlist = Playlist(
        id: 'pl_001',
        name: 'Chill Glass Vibes',
        description: 'Ambient study tracks',
        createdAt: DateTime(2026, 1, 1),
        tracks: [
          const MusicTrack(
            id: 'track_1',
            title: 'Ambient Glow',
            artist: 'Komorebi',
            album: 'Sanctuary',
            streamUrl: 'https://stream.example.com/1',
            duration: Duration(minutes: 4),
            source: TrackSource.audiusFull,
          ),
        ],
      );

      final json = playlist.toJson();
      final roundtrip = Playlist.fromJson(json);

      expect(roundtrip.id, playlist.id);
      expect(roundtrip.name, playlist.name);
      expect(roundtrip.tracks.length, 1);
      expect(roundtrip.tracks.first.title, 'Ambient Glow');
    });
  });
}
