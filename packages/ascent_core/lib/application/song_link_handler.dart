import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants/app_constants.dart';
import '../core/utils/share_links.dart';
import '../data/repositories/unified_music_repository.dart';
import '../domain/models/music_track.dart';
import 'audio_player_controller.dart';
import 'library_controller.dart';
import 'listen_along_controller.dart';

/// Plays the song a link points at (`ascentmusic://play/...` or a link on
/// the share domain).
class SongLinkHandler {
  final Ref _ref;

  SongLinkHandler(this._ref);

  /// Returns false if [link] isn't a song link or the song can't be found.
  Future<bool> open(String link) async {
    final listenCode = parseListenLink(link);
    if (listenCode != null) {
      return _ref.read(listenAlongProvider.notifier).join(listenCode);
    }
    final song = parseSongLink(link);
    if (song == null) {
      final playlistId = parsePlaylistLink(link);
      if (playlistId == null) return false;
      return _openPlaylist(playlistId);
    }

    final repo = _ref.read(musicRepositoryProvider);
    final track = switch (song) {
      DeezerSongRef(:final deezerId) => await repo.getTrackByDeezerId(deezerId),
      YoutubeSongRef(:final videoId) => await repo.getTrackByYoutubeId(videoId),
    };
    final player = _ref.read(audioPlayerProvider.notifier);
    if (track == null) {
      player.showNotice("Couldn't open that song link");
      return false;
    }
    player.playTrack(track, newQueue: [track]);
    return true;
  }

  Future<bool> _openPlaylist(String id) async {
    final player = _ref.read(audioPlayerProvider.notifier);
    try {
      final shared = await fetchSharedPlaylist(id);
      if (shared == null) throw StateError('not found');
      final repo = _ref.read(musicRepositoryProvider);
      final tracks = <MusicTrack>[];
      for (var start = 0; start < shared.paths.length; start += 20) {
        final batch = shared.paths.skip(start).take(20).map((path) async {
          final song = parseSongLink(
            'https://${AppConstants.shareDomain}/$path',
          );
          return switch (song) {
            DeezerSongRef(:final deezerId) => repo.getTrackByDeezerId(deezerId),
            YoutubeSongRef(:final videoId) => repo.getTrackByYoutubeId(videoId),
            _ => Future.value(null),
          };
        });
        tracks.addAll((await Future.wait(batch)).whereType<MusicTrack>());
      }
      if (tracks.isEmpty) throw StateError('empty');
      final playlist = await _ref
          .read(libraryControllerProvider.notifier)
          .addPlaylist(shared.name, tracks);
      _ref
          .read(libraryControllerProvider.notifier)
          .navigateTo(ActiveView.playlistDetail, playlistId: playlist.id);
      player.showNotice('Added playlist · ${playlist.name}');
      return true;
    } catch (_) {
      player.showNotice("Couldn't open that playlist link");
      return false;
    }
  }
}

final songLinkHandlerProvider = Provider<SongLinkHandler>(
  (ref) => SongLinkHandler(ref),
);
