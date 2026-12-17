import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../../domain/models/music_track.dart';
import 'youtube_player_api_service.dart';
import 'yt_dlp_service.dart';
import 'ytmusic_search_service.dart';

class YoutubeAudioService {
  final YoutubeExplode _yt;
  final HttpClient _probeClient = HttpClient();
  final YtDlpService _ytDlp = YtDlpService();
  final YoutubePlayerApiService _playerApi = YoutubePlayerApiService();
  final YtMusicSearchService _ytMusic = YtMusicSearchService();
  final Map<String, _CachedStream> _streamCache = {};

  YoutubeAudioService({YoutubeExplode? yt}) : _yt = yt ?? YoutubeExplode();

  /// Starts yt-dlp once so the first song played isn't slowed down by it
  /// loading from disk (and being scanned by antivirus).
  Future<void> warmUp() => _ytDlp.warmUp();

  /// Videos whose player-API link the player couldn't open or download;
  /// yt-dlp looks those up instead.
  final Set<String> _avoidPlayerApi = {};

  /// Drops the remembered stream link for [videoId], e.g. after the player
  /// couldn't open it.
  void forgetStream(String videoId) {
    _streamCache.remove(videoId);
    _avoidPlayerApi.add(videoId);
  }

  /// Search YouTube for full-length music tracks
  Future<List<MusicTrack>> searchTracks(String query, {int limit = 25}) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return [];

    try {
      final searchResults = await _yt.search.search(cleanQuery);
      final tracks = <MusicTrack>[];

      for (final video in searchResults) {
        if (tracks.length >= limit) break;
        // Ignore livestreams with unknown duration
        if (video.duration == null || video.duration! <= Duration.zero)
          continue;
        tracks.add(_trackFromVideo(video));
      }

      return tracks;
    } catch (e) {
      debugPrint('[YoutubeAudioService] Search error: $e');
      return [];
    }
  }

  /// The song for a YouTube video ID (used by song links).
  Future<MusicTrack?> getVideoTrack(String videoId) async {
    try {
      final video = await _yt.videos.get(videoId);
      if (video.duration == null || video.duration! <= Duration.zero)
        return null;
      return _trackFromVideo(video);
    } catch (e) {
      debugPrint('[YoutubeAudioService] Video lookup failed for $videoId: $e');
      return null;
    }
  }

  MusicTrack _trackFromVideo(Video video) {
    final art = video.thumbnails.highResUrl.isNotEmpty
        ? video.thumbnails.highResUrl
        : video.thumbnails.standardResUrl;
    return MusicTrack(
      id: 'yt_${video.id.value}',
      title: _cleanVideoTitle(video.title),
      artist: _cleanArtistName(video.author, video.title),
      album: '',
      artUrl: art,
      streamUrl: video.id.value, // resolved on playback
      duration: video.duration!,
      source: TrackSource.streamFull,
      extraMetadata: {
        'videoId': video.id.value,
        'channel': video.author,
        'uploadDate': video.uploadDate?.toIso8601String(),
      },
    );
  }

  /// Resolve a direct audio URL for a YouTube video ID, or null if YouTube
  /// won't actually serve the audio.
  Future<String?> getAudioStreamUrl(String videoId) async {
    final cached = _streamCache[videoId];
    if (cached != null && DateTime.now().isBefore(cached.expiresAt)) {
      return cached.url;
    }

    String? remember(String url) {
      // YouTube stream URLs expire after ~6 hours
      _streamCache[videoId] = _CachedStream(
        url: url,
        expiresAt: DateTime.now().add(const Duration(hours: 3)),
      );
      return url;
    }

    // The quick direct request first, then yt-dlp, then other ways YouTube
    // still answers when it blocks one (it regularly breaks single clients),
    // then an updated yt-dlp
    final url =
        await _viaPlayerApi(videoId) ??
        await _viaYtDlp(videoId) ??
        await _viaManifest(videoId) ??
        await _viaManifest(
          videoId,
          clients: [YoutubeApiClient.androidVr, YoutubeApiClient.tv],
        ) ??
        await _viaYtDlp(videoId, playerClient: 'tv') ??
        await _viaYtDlp(videoId, playerClient: 'ios,mweb') ??
        await _afterYtDlpUpdate(videoId);
    if (url != null) {
      _failuresInARow = 0;
      return remember(url);
    }
    _failuresInARow++;
    if (_failuresInARow >= 2) {
      _report('YouTube is blocking playback right now');
    }
    return null;
  }

  Future<String?> _viaPlayerApi(String videoId) async {
    if (_avoidPlayerApi.contains(videoId)) return null;
    final url = await _playerApi.audioUrl(videoId);
    if (url != null && await _deliversAudio(Uri.parse(url))) return url;
    return null;
  }

  Future<String?> _viaYtDlp(String videoId, {String? playerClient}) async {
    final url = await _ytDlp.getAudioUrl(videoId, playerClient: playerClient);
    if (url != null && await _deliversAudio(Uri.parse(url))) return url;
    return null;
  }

  Future<String?> _viaManifest(
    String videoId, {
    List<YoutubeApiClient>? clients,
  }) async {
    try {
      final manifest = await _yt.videos.streamsClient
          .getManifest(videoId, ytClients: clients)
          .timeout(const Duration(seconds: 15));
      for (final audio in manifest.audioOnly.sortByBitrate().reversed.take(3)) {
        if (await _deliversAudio(audio.url)) return audio.url.toString();
      }
      debugPrint(
        '[YoutubeAudioService] No stream for $videoId delivered audio (likely PO-token blocked)',
      );
    } catch (e) {
      debugPrint(
        '[YoutubeAudioService] Manifest resolution error for $videoId: $e',
      );
    }
    return null;
  }

  /// When nothing works YouTube has most likely changed something that a
  /// newer yt-dlp already handles: update it and try once more.
  Future<String?> _afterYtDlpUpdate(String videoId) async {
    _report('YouTube changed something · updating the player…');
    if (!await _ytDlp.updateNow()) return null;
    return _viaYtDlp(videoId);
  }

  int _failuresInARow = 0;

  /// Messages about why playback struggles, for the player to show.
  static final _status = StreamController<String>.broadcast();
  static Stream<String> get statusMessages => _status.stream;
  static void _report(String message) {
    debugPrint('[YoutubeAudioService] $message');
    _status.add(message);
  }

  /// Without a proof-of-origin token YouTube serves only about the first 1MB
  /// of a stream and answers 403 after that, so probe a range past that point.
  /// Small files are probed at their end instead (the link carries the file
  /// size): a range past the end answers 416 even for blocked links, which
  /// used to let them through and fail in the player.
  Future<bool> _deliversAudio(Uri url) async {
    final start = probeRangeStart(url);
    try {
      final req = await _probeClient
          .getUrl(url)
          .timeout(const Duration(seconds: 5));
      req.headers.set(HttpHeaders.rangeHeader, 'bytes=$start-${start + 65535}');
      final res = await req.close().timeout(const Duration(seconds: 5));
      await res.drain<void>();
      return res.statusCode == HttpStatus.partialContent ||
          res.statusCode == HttpStatus.ok;
    } catch (_) {
      return false;
    }
  }

  @visibleForTesting
  static int probeRangeStart(Uri url) {
    const probeOffset = 1200000;
    final length = int.tryParse(url.queryParameters['clen'] ?? '');
    if (length == null || length > probeOffset + 65536) return probeOffset;
    return math.max(0, length - 65536);
  }

  /// Finds the official YouTube Music upload of a catalog song: by ISRC
  /// first (exact recording), then by artist + title, accepting only results
  /// that match the song's title and length.
  ///
  /// Both searches run at once through YouTube Music's web API (about half a
  /// second); yt-dlp's slower search is only the fallback when that fails.
  Future<MusicTrack?> resolveCatalogSong(
    MusicTrack track, {
    String? isrc,
  }) async {
    final queries = [?isrc, '${track.artist} ${track.title}'];
    final searches = await Future.wait(queries.map(_ytMusic.searchSongs));

    if (searches.every((results) => results == null)) {
      return _resolveCatalogSongWithYtDlp(track, queries, isrc);
    }

    final tried = <String>{};
    for (var i = 0; i < queries.length; i++) {
      // Only the top result counts: further down are other songs, edits and
      // covers that merely share words with the query
      final song = searches[i]?.firstOrNull;
      if (song == null || !tried.add(song.videoId)) continue;
      final tolerance = Duration(seconds: queries[i] == isrc ? 8 : 3);
      if (!catalogMatch(
        foundTitle: song.title,
        foundDuration: song.duration,
        title: track.title,
        duration: track.duration,
        tolerance: tolerance,
      )) {
        debugPrint(
          '[YoutubeAudioService] "${queries[i]}": "${song.title}" '
          '(${song.duration.inSeconds}s) is another song, rejected',
        );
        continue;
      }
      final url = await getAudioStreamUrl(song.videoId);
      if (url == null) continue;
      return track.copyWith(
        streamUrl: url,
        duration: song.duration,
        extraMetadata: {
          ...?track.extraMetadata,
          'resolvedVideoId': song.videoId,
        },
      );
    }
    return null;
  }

  Future<MusicTrack?> _resolveCatalogSongWithYtDlp(
    MusicTrack track,
    List<String> queries,
    String? isrc,
  ) async {
    for (final query in queries) {
      final song = await _ytDlp.findSong(
        query: query,
        title: track.title,
        duration: track.duration,
        // An ISRC hit is the exact recording; catalogs just disagree on
        // trailing silence by a few seconds
        tolerance: Duration(seconds: query == isrc ? 8 : 3),
      );
      if (song == null || !await _deliversAudio(Uri.parse(song.url))) continue;
      _streamCache[song.videoId] = _CachedStream(
        url: song.url,
        expiresAt: DateTime.now().add(const Duration(hours: 3)),
      );
      return track.copyWith(
        streamUrl: song.url,
        duration: song.duration,
        extraMetadata: {
          ...?track.extraMetadata,
          'resolvedVideoId': song.videoId,
        },
      );
    }
    return null;
  }

  /// Whether a search result is the catalog song: within [tolerance] of its
  /// length, and the same title (ignoring bracketed extras like "(feat. X)").
  static bool catalogMatch({
    required String foundTitle,
    required Duration foundDuration,
    required String title,
    required Duration duration,
    Duration tolerance = const Duration(seconds: 3),
  }) {
    if ((foundDuration - duration).abs() > tolerance) return false;
    final found = YtDlpService.normalizeTitle(foundTitle);
    final wanted = YtDlpService.normalizeTitle(title);
    return found == wanted || found.startsWith(wanted);
  }

  /// Upgrade/resolve any track (preview or YouTube ID) into a playable full-length stream
  Future<MusicTrack?> resolvePlayableTrack(MusicTrack track) async {
    // 1. If it's a local file, it's already directly playable
    if (track.source == TrackSource.localFile) {
      return track;
    }

    // 2. If it's an Audius full stream, verify it has a direct http URL
    if (track.source == TrackSource.audiusFull &&
        track.streamUrl.startsWith('http')) {
      return track;
    }

    // 3. YouTube stream: always re-resolve from the video ID, since stored
    // stream URLs expire.
    final videoId = youtubeVideoIdOf(track);
    if (videoId != null) {
      final resolved = await getAudioStreamUrl(videoId);
      return resolved == null ? null : track.copyWith(streamUrl: resolved);
    }

    // 4. Catalog (Deezer/iTunes) song: find the same recording on YouTube
    if (track.source == TrackSource.deezerPreview ||
        track.source == TrackSource.itunesPreview) {
      try {
        final searchResults = await _yt.search.search(
          '${track.artist} - ${track.title} audio',
        );
        for (final video in _bestMatches(track, searchResults).take(2)) {
          final audioUrl = await getAudioStreamUrl(video.id.value);
          if (audioUrl != null) {
            return track.copyWith(
              streamUrl: audioUrl,
              duration: video.duration ?? track.duration,
              extraMetadata: {
                ...?track.extraMetadata,
                'resolvedVideoId': video.id.value,
              },
            );
          }
        }
      } catch (e) {
        debugPrint('[YoutubeAudioService] Upgrade preview track error: $e');
      }
    }

    // Fallback: return original track
    return track;
  }

  static final _variantWords = RegExp(
    r'\b(sped ?up|slowed|reverb|nightcore|8d|live|cover|karaoke|instrumental|remix|acoustic|reaction|1 hour|loop)\b',
    caseSensitive: false,
  );

  /// YouTube results that are plausibly the same recording as [track]: close
  /// in length, mentioning the title, and not an edit/cover the song isn't.
  /// Official "Artist - Topic" uploads come first.
  static List<Video> _bestMatches(MusicTrack track, List<Video> videos) {
    String norm(String s) => s
        .toLowerCase()
        .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
        .trim();
    final title = norm(track.title.replaceAll(RegExp(r'\(.*?\)|\[.*?\]'), ''));
    final songVariant = _variantWords.hasMatch(track.title);

    final matches = videos.where((v) {
      final d = v.duration;
      if (d == null || (d - track.duration).abs() > const Duration(seconds: 3))
        return false;
      if (!norm(v.title).contains(title)) return false;
      return songVariant || !_variantWords.hasMatch(v.title);
    }).toList();
    matches.sort((a, b) {
      final aTopic = a.author.endsWith(' - Topic') ? 0 : 1;
      final bTopic = b.author.endsWith(' - Topic') ? 0 : 1;
      if (aTopic != bTopic) return aTopic - bTopic;
      return (a.duration! - track.duration).abs().compareTo(
        (b.duration! - track.duration).abs(),
      );
    });
    return matches;
  }

  /// The YouTube video behind a track, if any.
  static String? youtubeVideoIdOf(MusicTrack track) {
    final meta = track.extraMetadata;
    final id = meta?['videoId'] ?? meta?['resolvedVideoId'];
    if (id is String && id.isNotEmpty) return id;
    if (track.source == TrackSource.streamFull &&
        !track.streamUrl.startsWith('http')) {
      return track.streamUrl;
    }
    return null;
  }

  String _cleanVideoTitle(String raw) {
    return raw
        .replaceAll(RegExp(r'\s*\(Official.*?\)', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*\[Official.*?\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*\(Lyric.*?\)', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*\[Lyric.*?\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*\(Audio.*?\)', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*\[Audio.*?\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*\(4K.*?\)', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*\[4K.*?\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*\(HD.*?\)', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*\[HD.*?\]', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s*\|.*$'), '')
        .trim();
  }

  String _cleanArtistName(String channel, String title) {
    if (title.contains(' - ')) {
      final parts = title.split(' - ');
      if (parts.isNotEmpty && parts.first.trim().isNotEmpty) {
        return parts.first.trim();
      }
    }
    return channel
        .replaceAll(RegExp(r'\s*-?\s*Topic$', caseSensitive: false), '')
        .trim();
  }

  void close() {
    _probeClient.close(force: true);
    _yt.close();
  }
}

class _CachedStream {
  final String url;
  final DateTime expiresAt;

  _CachedStream({required this.url, required this.expiresAt});
}
