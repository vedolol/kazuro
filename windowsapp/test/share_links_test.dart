import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/core/utils/share_links.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:flutter_test/flutter_test.dart';

MusicTrack _t(
  String id, {
  Map<String, dynamic>? meta,
  TrackSource source = TrackSource.deezerPreview,
}) => MusicTrack(
  id: id,
  title: 'T',
  artist: 'A',
  album: '',
  streamUrl: 'http://x',
  duration: const Duration(minutes: 3),
  source: source,
  extraMetadata: meta,
);

void main() {
  test('song ids round-trip and stay short', () {
    for (final n in [1, 61, 62, 3135556, 2723422712, 4294967295]) {
      expect(decodeSongId(encodeSongId(n)), n);
    }
    expect(encodeSongId(3135556), 'D9hU');
    expect(encodeSongId(2723422712).length, lessThanOrEqualTo(6));
    expect(decodeSongId('bad!'), isNull);
    expect(decodeSongId(''), isNull);
  });

  test('parses app and web links, rejects others', () {
    final web = parseSongLink('https://${AppConstants.shareDomain}/D9hU');
    expect(web, isA<DeezerSongRef>());
    expect((web as DeezerSongRef).deezerId, 3135556);

    final app = parseSongLink('kazuro://play/D9hU/');
    expect((app as DeezerSongRef).deezerId, 3135556);

    final yt = parseSongLink('kazuro://play/y/dQw4w9WgXcQ');
    expect((yt as YoutubeSongRef).videoId, 'dQw4w9WgXcQ');

    expect(parseSongLink('https://evil.example.org/D9hU'), isNull);
    expect(parseSongLink('kazuro://play/y/too_short'), isNull);
    expect(parseSongLink('kazuro://other/D9hU'), isNull);
    // Links shared before the rename still work
    expect(parseSongLink('ascentmusic://play/D9hU'), isNotNull);
  });

  test('share links prefer the Deezer song, then YouTube, else none', () {
    expect(
      shareLinkFor(
        _t('deezer_3135556', meta: {'resolvedVideoId': 'dQw4w9WgXcQ'}),
      ),
      'https://${AppConstants.shareDomain}/D9hU',
    );
    expect(
      shareLinkFor(
        _t(
          'yt_dQw4w9WgXcQ',
          meta: {'videoId': 'dQw4w9WgXcQ'},
          source: TrackSource.streamFull,
        ),
      ),
      'https://${AppConstants.shareDomain}/y/dQw4w9WgXcQ',
    );
    expect(shareLinkFor(_t('local_1', source: TrackSource.localFile)), isNull);
  });
}
