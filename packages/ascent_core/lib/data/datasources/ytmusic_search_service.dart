import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

typedef YtMusicSong = ({
  String videoId,
  String title,
  String artist,
  Duration duration,
});

/// Searches YouTube Music's "Songs" shelf through its web API.
///
/// Much quicker than asking yt-dlp (one HTTP request instead of starting a
/// process and loading the search page), so finding the recording for a song
/// takes about half a second.
class YtMusicSearchService {
  final Dio _dio;

  YtMusicSearchService({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 6),
              receiveTimeout: const Duration(seconds: 8),
            ),
          );

  /// Results filtered to songs (not videos, albums or artists).
  static const _songsFilter = 'EgWKAQIIAWoKEAkQBRAKEAMQBA==';

  /// Songs matching [query], best match first. Null when the search itself
  /// failed (offline, API change), so callers can fall back to yt-dlp.
  Future<List<YtMusicSong>?> searchSongs(String query) async {
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        'https://music.youtube.com/youtubei/v1/search?prettyPrint=false',
        data: {
          'context': {
            'client': {
              'clientName': 'WEB_REMIX',
              'clientVersion': '1.20251020.01.00',
              'hl': 'en',
              'gl': 'US',
            },
          },
          'query': query,
          'params': _songsFilter,
        },
        options: Options(
          headers: {
            'Origin': 'https://music.youtube.com',
            'User-Agent':
                'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
                '(KHTML, like Gecko) Chrome/130.0 Safari/537.36',
          },
        ),
      );
      final data = res.data;
      if (data == null) return null;
      return parseSongs(data);
    } catch (e) {
      debugPrint('[YtMusicSearch] "$query" failed: $e');
      return null;
    }
  }

  @visibleForTesting
  static List<YtMusicSong> parseSongs(Map<String, dynamic> response) {
    final songs = <YtMusicSong>[];
    void walk(Object? node) {
      if (node is Map) {
        final item = node['musicResponsiveListItemRenderer'];
        if (item is Map) {
          final song = _songFrom(item);
          if (song != null) songs.add(song);
          return;
        }
        node.values.forEach(walk);
      } else if (node is List) {
        node.forEach(walk);
      }
    }

    walk(response);
    return songs;
  }

  static YtMusicSong? _songFrom(Map item) {
    final videoId = (item['playlistItemData'] as Map?)?['videoId'];
    if (videoId is! String || videoId.isEmpty) return null;
    final columns = [
      for (final column in (item['flexColumns'] as List? ?? const []))
        [
          for (final run
              in ((column as Map?)?['musicResponsiveListItemFlexColumnRenderer']
                          as Map?)?['text']?['runs']
                      as List? ??
                  const [])
            ((run as Map)['text'] as String? ?? ''),
        ],
    ];
    if (columns.length < 2 || columns[0].isEmpty) return null;

    // Second column: "Artist • Album • 3:19" (separators are runs too)
    final details = columns[1]
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty && s != '•' && s != '&' && s != ',')
        .toList();
    Duration? duration;
    for (final part in details.reversed) {
      final match = RegExp(r'^(?:(\d+):)?(\d+):(\d{2})$').firstMatch(part);
      if (match != null) {
        duration = Duration(
          hours: int.parse(match.group(1) ?? '0'),
          minutes: int.parse(match.group(2)!),
          seconds: int.parse(match.group(3)!),
        );
        break;
      }
    }
    if (duration == null) return null;
    return (
      videoId: videoId,
      title: columns[0].join(),
      artist: details.isEmpty ? '' : details.first,
      duration: duration,
    );
  }
}
