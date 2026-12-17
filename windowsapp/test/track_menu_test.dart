import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:ascent_music/presentation/windows_shell/widgets/track_context_menu.dart';
import 'package:flutter_test/flutter_test.dart';

MusicTrack _t(
  String id,
  String title,
  String artist, {
  Map<String, dynamic>? meta,
  TrackSource source = TrackSource.deezerPreview,
}) => MusicTrack(
  id: id,
  title: title,
  artist: artist,
  album: '',
  streamUrl: 'http://x',
  duration: const Duration(minutes: 3),
  source: source,
  extraMetadata: meta,
);

void main() {
  test('hidden songs match by id and by title + artist from any source', () {
    final state = LibraryState(
      hiddenTracks: [_t('deezer_1', 'The Largest', 'BigXthaPlug')],
    );
    expect(state.isTrackHidden(_t('deezer_1', 'x', 'y')), isTrue);
    expect(
      state.isTrackHidden(
        _t('yt_abc', 'The Largest (Official Audio)', 'BigXthaPlug'),
      ),
      isTrue,
    );
    expect(
      state.isTrackHidden(_t('deezer_2', 'The Largest', 'Lil Scoom89')),
      isFalse,
    );
    expect(
      state
          .withoutHidden([
            _t('deezer_3', 'Other', 'Artist'),
            _t('deezer_1', 'a', 'b'),
          ])
          .map((t) => t.id),
      ['deezer_3'],
    );
  });

  test('song links point at the share domain', () {
    expect(
      trackLink(
        _t(
          'deezer_3135556',
          'A',
          'B',
          meta: {'resolvedVideoId': 'dQw4w9WgXcQ'},
        ),
      ),
      'https://${AppConstants.shareDomain}/D9hU',
    );
    expect(
      trackLink(_t('local_1', 'A', 'B', source: TrackSource.localFile)),
      isNull,
    );
  });
}
