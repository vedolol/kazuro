import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

/// Gets a song's audio link straight from YouTube's player API, asking as
/// the visionOS app: the client yt-dlp itself uses when it has no JavaScript
/// runtime, whose links need no signature or throttling fixes.
///
/// It is one HTTP request (about 0.1 s) instead of starting yt-dlp, which on
/// Android boots a bundled Python and takes several seconds per song. yt-dlp
/// stays the fallback for when YouTube changes something here.
class YoutubePlayerApiService {
  final Dio _dio;

  YoutubePlayerApiService({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 6),
              receiveTimeout: const Duration(seconds: 8),
            ),
          );

  // From yt-dlp's client list (yt_dlp/extractor/youtube/_base.py)
  static const _userAgent =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 '
      '(KHTML, like Gecko) Version/26.0 Safari/605.1.15';
  static const _client = {
    'clientName': 'VISIONOS',
    'clientVersion': '1.02',
    'deviceMake': 'Apple',
    'deviceModel': 'RealityDevice17,1',
    'userAgent': _userAgent,
    'osName': 'visionOS',
    'osVersion': '26.5.23O471',
    'hl': 'en',
  };

  /// Without a visitor ID YouTube asks to "confirm you're not a bot", but
  /// hands one out in that same answer; it's kept for later requests.
  String? _visitorData;

  /// The best audio-only link for [videoId], or null when YouTube didn't
  /// give one (yt-dlp is asked instead then).
  Future<String?> audioUrl(String videoId) async {
    try {
      for (var attempt = 0; attempt < 2; attempt++) {
        final sent = _visitorData;
        final data = await _player(videoId, sent);
        final url = bestAudioUrl(data);
        if (url != null) return url;
        final fresh = (data['responseContext'] as Map?)?['visitorData'];
        if (fresh is! String || fresh.isEmpty || fresh == sent) {
          final status = data['playabilityStatus'] as Map?;
          debugPrint(
            '[YoutubePlayerApi] $videoId: ${status?['status']} ${status?['reason'] ?? ''}',
          );
          return null;
        }
        _visitorData = fresh;
      }
    } catch (e) {
      debugPrint('[YoutubePlayerApi] $videoId failed: $e');
    }
    return null;
  }

  Future<Map<String, dynamic>> _player(String videoId, String? visitor) async {
    final res = await _dio.post<Map<String, dynamic>>(
      'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
      data: {
        'context': {
          'client': {..._client, 'visitorData': ?visitor},
        },
        'videoId': videoId,
        'playbackContext': {
          'contentPlaybackContext': {'html5Preference': 'HTML5_PREF_WANTS'},
        },
        'contentCheckOk': true,
        'racyCheckOk': true,
      },
      options: Options(
        headers: {
          'User-Agent': _userAgent,
          'X-YouTube-Client-Name': '101',
          'X-YouTube-Client-Version': _client['clientVersion'],
          'Origin': 'https://www.youtube.com',
          'X-Goog-Visitor-Id': ?visitor,
        },
      ),
    );
    return res.data ?? const {};
  }

  /// The highest-bitrate audio-only format that has a direct link, skipping
  /// volume-compressed (DRC) copies and dubbed audio tracks when the
  /// original is there.
  @visibleForTesting
  static String? bestAudioUrl(Map<String, dynamic> response) {
    final streaming = response['streamingData'] as Map?;
    final formats = [
      for (final format in streaming?['adaptiveFormats'] as List? ?? const [])
        if (format is Map &&
            format['url'] is String &&
            (format['mimeType'] as String? ?? '').startsWith('audio/'))
          format,
    ];
    if (formats.isEmpty) return null;
    int rank(Map format) {
      final track = format['audioTrack'] as Map?;
      final dubbed = track != null && track['audioIsDefault'] != true;
      return (format['isDrc'] == true ? 2 : 0) + (dubbed ? 1 : 0);
    }

    formats.sort((a, b) {
      final byRank = rank(a).compareTo(rank(b));
      if (byRank != 0) return byRank;
      return ((b['bitrate'] as num?) ?? 0).compareTo(
        (a['bitrate'] as num?) ?? 0,
      );
    });
    return formats.first['url'] as String;
  }
}
