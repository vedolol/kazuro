import 'package:dio/dio.dart';

import '../../data/datasources/youtube_audio_service.dart';
import '../../domain/models/music_track.dart';
import '../../domain/models/playlist.dart';
import '../constants/app_constants.dart';

/// Song links: `https://<shareDomain>/<id>` on the web, and
/// `ascentmusic://play/<id>`, which the web page uses to open the app.
///
/// `<id>` is the Deezer track number in base 62 (short, permanent, and the
/// app turns it into the exact recording), or `y/<videoId>` for songs that
/// only exist on YouTube.

const _alphabet =
    '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz';

String encodeSongId(int deezerId) {
  if (deezerId <= 0) throw ArgumentError.value(deezerId, 'deezerId');
  var n = deezerId;
  final out = StringBuffer();
  while (n > 0) {
    out.write(_alphabet[n % 62]);
    n ~/= 62;
  }
  return out.toString().split('').reversed.join();
}

int? decodeSongId(String id) {
  if (id.isEmpty || id.length > 10) return null;
  var n = 0;
  for (final ch in id.split('')) {
    final digit = _alphabet.indexOf(ch);
    if (digit < 0) return null;
    n = n * 62 + digit;
  }
  return n > 0 ? n : null;
}

/// What a link points at.
sealed class SongRef {
  const SongRef();
}

class DeezerSongRef extends SongRef {
  final int deezerId;
  const DeezerSongRef(this.deezerId);
}

class YoutubeSongRef extends SongRef {
  final String videoId;
  const YoutubeSongRef(this.videoId);
}

final _videoIdPattern = RegExp(r'^[A-Za-z0-9_-]{11}$');
final _playlistIdPattern = RegExp(r'^[A-Za-z0-9_-]{10}$');

/// The path part of a link (`D9hU` or `y/dQw4w9WgXcQ`) as a song.
SongRef? _parsePath(List<String> segments) {
  final parts = segments.where((s) => s.isNotEmpty).toList();
  if (parts.length == 1) {
    final id = decodeSongId(parts.single);
    return id == null ? null : DeezerSongRef(id);
  }
  if (parts.length == 2 &&
      parts.first == 'y' &&
      _videoIdPattern.hasMatch(parts.last)) {
    return YoutubeSongRef(parts.last);
  }
  return null;
}

/// Parses `ascentmusic://play/<id>` and `https://<shareDomain>/<id>` links.
SongRef? parseSongLink(String link) {
  final uri = Uri.tryParse(link.trim());
  if (uri == null) return null;
  if (uri.scheme == AppConstants.linkScheme && uri.host == 'play')
    return _parsePath(uri.pathSegments);
  if ((uri.scheme == 'https' || uri.scheme == 'http') &&
      uri.host == AppConstants.shareDomain) {
    return _parsePath(uri.pathSegments);
  }
  return null;
}

/// The `<id>` path for [track], or null if it can't be linked to.
String? songPath(MusicTrack track) {
  if (track.id.startsWith('deezer_')) {
    final id = int.tryParse(track.id.substring(7));
    if (id != null) return encodeSongId(id);
  }
  final videoId = YoutubeAudioService.youtubeVideoIdOf(track);
  if (videoId != null && _videoIdPattern.hasMatch(videoId)) return 'y/$videoId';
  return null;
}

/// The link to share for [track], e.g. `https://music.kazuro.lol/D9hU`.
String? shareLinkFor(MusicTrack track) {
  final path = songPath(track);
  return path == null ? null : 'https://${AppConstants.shareDomain}/$path';
}

/// The shared-playlist id in `https://<shareDomain>/p/<id>` or
/// `ascentmusic://playlist/<id>`.
String? parsePlaylistLink(String link) {
  final uri = Uri.tryParse(link.trim());
  if (uri == null) return null;
  final parts = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  if (uri.scheme == AppConstants.linkScheme &&
      uri.host == 'playlist' &&
      parts.length == 1) {
    return _playlistIdPattern.hasMatch(parts.single) ? parts.single : null;
  }
  if ((uri.scheme == 'https' || uri.scheme == 'http') &&
      uri.host == AppConstants.shareDomain &&
      parts.length == 2 &&
      parts.first == 'p') {
    return _playlistIdPattern.hasMatch(parts.last) ? parts.last : null;
  }
  return null;
}

/// The room code in `https://<shareDomain>/listen/<code>` or
/// `ascentmusic://listen/<code>`.
String? parseListenLink(String link) {
  final uri = Uri.tryParse(link.trim());
  if (uri == null) return null;
  if (uri.scheme == AppConstants.linkScheme && uri.host == 'listen') {
    final parts = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    return parts.length == 1 && _listenCodePattern.hasMatch(parts.single)
        ? parts.single
        : null;
  }
  if ((uri.scheme == 'https' || uri.scheme == 'http') &&
      uri.host == AppConstants.shareDomain) {
    final parts = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (parts.length == 2 &&
        parts.first == 'listen' &&
        _listenCodePattern.hasMatch(parts.last)) {
      return parts.last;
    }
  }
  return null;
}

/// The public invite link for a listen along room.
String listenLinkFor(String code) =>
    'https://${AppConstants.shareDomain}/listen/$code';

final _listenCodePattern = RegExp(r'^\d{6}$');

class PlaylistShareResult {
  final String url;
  final int shared;

  const PlaylistShareResult(this.url, this.shared);
}

/// Uploads only public catalog references. Local paths and expiring stream
/// URLs never leave the device.
Future<PlaylistShareResult> sharePlaylist(
  Playlist playlist, {
  Dio? client,
}) async {
  final tracks = [
    for (final track in playlist.tracks)
      if (songPath(track) case final String path)
        {
          'path': path,
          'title': track.title,
          'artist': track.artist,
          'artUrl': track.artUrl ?? '',
        },
  ];
  if (tracks.isEmpty) throw StateError('This playlist has no shareable songs');
  final coverUrl = playlist.customCoverUrl;
  final response = await (client ?? Dio()).post<Map<String, dynamic>>(
    '${AppConstants.syncBaseUrl}/api/playlists',
    data: {
      'name': playlist.name,
      'description': playlist.description,
      'coverUrl': coverUrl != null && coverUrl.startsWith('http')
          ? coverUrl
          : '',
      'tracks': tracks,
    },
  );
  final data = response.data;
  final id = data?['id'] as String?;
  if (id == null || !_playlistIdPattern.hasMatch(id))
    throw StateError("Couldn't create playlist link");
  return PlaylistShareResult(
    'https://${AppConstants.shareDomain}/p/$id',
    (data?['shared'] as num?)?.toInt() ?? tracks.length,
  );
}

Future<({String name, List<String> paths})?> fetchSharedPlaylist(
  String id, {
  Dio? client,
}) async {
  if (!_playlistIdPattern.hasMatch(id)) return null;
  final response = await (client ?? Dio()).get<Map<String, dynamic>>(
    '${AppConstants.syncBaseUrl}/api/playlists/$id',
  );
  final data = response.data;
  if (data == null) return null;
  final name = (data['name'] as String? ?? '').trim();
  final paths = [
    for (final item in (data['tracks'] as List? ?? const []))
      if (item is Map && item['path'] is String) item['path'] as String,
  ];
  return name.isEmpty || paths.isEmpty ? null : (name: name, paths: paths);
}
