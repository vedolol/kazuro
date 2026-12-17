import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/constants/app_constants.dart';
import '../../domain/models/music_track.dart';
import 'deezer_credits_service.dart';

class DeezerItunesApiService {
  final Dio _dio;

  DeezerItunesApiService({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 10),
              headers: {'Accept': 'application/json'},
            ),
          );

  /// Fetch top mainstream chart tracks from Deezer
  Future<List<MusicTrack>> getDeezerChartTracks({int limit = 25}) async {
    try {
      final response = await _dio.get(
        '${AppConstants.deezerBaseUrl}/chart/0/tracks',
        queryParameters: {'limit': limit},
      );

      if (response.statusCode == 200 && response.data != null) {
        final data = response.data['data'] as List<dynamic>?;
        if (data != null) {
          return data
              .map((item) => _parseDeezerTrack(item as Map<String, dynamic>))
              .whereType<MusicTrack>()
              .toList();
        }
      }
    } catch (e) {
      debugPrint('[DeezerItunesApiService] Error fetching Deezer charts: $e');
    }
    return [];
  }

  /// Search tracks on Deezer
  Future<List<MusicTrack>> searchDeezer(String query, {int limit = 20}) async {
    if (query.trim().isEmpty) return [];
    try {
      final response = await _dio.get(
        '${AppConstants.deezerBaseUrl}/search',
        queryParameters: {'q': query, 'limit': limit},
      );

      if (response.statusCode == 200 && response.data != null) {
        final data = response.data['data'] as List<dynamic>?;
        if (data != null) {
          return data
              .map((item) => _parseDeezerTrack(item as Map<String, dynamic>))
              .whereType<MusicTrack>()
              .toList();
        }
      }
    } catch (e) {
      debugPrint('[DeezerItunesApiService] Deezer search error: $e');
    }
    return [];
  }

  /// A single Deezer track (used by song links).
  Future<MusicTrack?> getTrack(int deezerTrackId) async {
    try {
      final response = await _dio.get(
        '${AppConstants.deezerBaseUrl}/track/$deezerTrackId',
      );
      final data = response.data;
      if (data is! Map<String, dynamic> || data['error'] != null) return null;
      return _parseDeezerTrack(data);
    } catch (e) {
      debugPrint(
        '[DeezerItunesApiService] Track lookup failed for $deezerTrackId: $e',
      );
      return null;
    }
  }

  /// Fresh details for a Deezer track: the ISRC (unique recording code,
  /// which pins down explicit vs clean, original vs remaster), its real
  /// length, and a new preview link (old ones expire).
  Future<({String? isrc, Duration duration, String? preview})?> getTrackDetails(
    String deezerTrackId,
  ) async {
    try {
      final response = await _dio.get(
        '${AppConstants.deezerBaseUrl}/track/$deezerTrackId',
      );
      final data = response.data;
      if (data is! Map || data['error'] != null) return null;
      final isrc = data['isrc'] as String?;
      final preview = data['preview'] as String?;
      return (
        isrc: isrc == null || isrc.isEmpty ? null : isrc,
        duration: Duration(seconds: (data['duration'] as num?)?.toInt() ?? 0),
        preview: preview == null || preview.isEmpty ? null : preview,
      );
    } catch (e) {
      debugPrint(
        '[DeezerItunesApiService] Track details failed for $deezerTrackId: $e',
      );
      return null;
    }
  }

  /// JSON from any Deezer endpoint (e.g. `/artist/27`), or null.
  Future<Map<String, dynamic>?> getJson(
    String path, {
    Map<String, dynamic>? query,
  }) async {
    try {
      final response = await _dio.get(
        '${AppConstants.deezerBaseUrl}$path',
        queryParameters: query,
      );
      final data = response.data;
      if (data is! Map<String, dynamic> || data['error'] != null) return null;
      return data;
    } catch (e) {
      debugPrint('[DeezerItunesApiService] $path failed: $e');
      return null;
    }
  }

  /// Songs from a Deezer list endpoint such as `/artist/27/radio`.
  Future<List<MusicTrack>> getTrackList(
    String path, {
    Map<String, dynamic>? query,
  }) async {
    final data = (await getJson(path, query: query))?['data'];
    if (data is! List) return [];
    return data
        .whereType<Map<String, dynamic>>()
        .map(_parseDeezerTrack)
        .whereType<MusicTrack>()
        .toList();
  }

  /// Search tracks on iTunes (Apple Music preview engine)
  Future<List<MusicTrack>> searchItunes(String query, {int limit = 25}) async {
    if (query.trim().isEmpty) return [];
    try {
      final response = await _dio.get(
        '${AppConstants.itunesBaseUrl}/search',
        queryParameters: {
          'term': query,
          'media': 'music',
          'entity': 'song',
          'limit': limit,
        },
      );

      if (response.statusCode == 200 && response.data != null) {
        final results = response.data['results'] as List<dynamic>?;
        if (results != null) {
          return results
              .map((item) => _parseItunesTrack(item as Map<String, dynamic>))
              .whereType<MusicTrack>()
              .toList();
        }
      }
    } catch (e) {
      debugPrint('[DeezerItunesApiService] iTunes search error: $e');
    }
    return [];
  }

  MusicTrack? _parseDeezerTrack(Map<String, dynamic> json) {
    try {
      final id = json['id']?.toString();
      final preview = json['preview'] as String?;
      if (id == null || preview == null || preview.isEmpty) return null;

      final title = json['title'] as String? ?? 'Untitled';
      final artistObj = json['artist'] as Map<String, dynamic>?;
      final artist = artistObj?['name'] as String? ?? 'Unknown Artist';
      final albumObj = json['album'] as Map<String, dynamic>?;
      final album = albumObj?['title'] as String? ?? 'Single';

      // Cover XL or large
      final artUrl =
          albumObj?['cover_xl'] as String? ??
          albumObj?['cover_big'] as String? ??
          albumObj?['cover_medium'] as String?;

      final durationSec = (json['duration'] as num?)?.toInt() ?? 30;
      final contributors = DeezerCreditsService.contributorsOf(json);

      return MusicTrack(
        id: 'deezer_$id',
        title: title,
        artist: artist,
        album: album,
        artUrl: artUrl,
        streamUrl: preview,
        // Full song length; the 30s preview is only a fallback for playback
        duration: Duration(seconds: durationSec),
        source: TrackSource.deezerPreview,
        extraMetadata: {
          'deezerRank': json['rank'],
          'deezerArtistId': artistObj?['id'],
          'deezerAlbumId': albumObj?['id'],
          'explicitLyrics': json['explicit_lyrics'],
          // 3 = "edited", i.e. a censored/clean version
          'explicitContent': json['explicit_content_lyrics'],
          // All the song's artists, when Deezer lists them here
          if (contributors.isNotEmpty)
            'artists': [
              for (final artist in contributors) [artist.id, artist.name],
            ],
        },
      );
    } catch (e) {
      debugPrint('[DeezerItunesApiService] Parse Deezer error: $e');
      return null;
    }
  }

  MusicTrack? _parseItunesTrack(Map<String, dynamic> json) {
    try {
      final id = json['trackId']?.toString();
      final previewUrl = json['previewUrl'] as String?;
      if (id == null || previewUrl == null || previewUrl.isEmpty) return null;

      final title = json['trackName'] as String? ?? 'Untitled';
      final artist = json['artistName'] as String? ?? 'Unknown Artist';
      final album = json['collectionName'] as String? ?? 'Single';

      // Upscale 100x100 to 1000x1000 for crystal-clear Cover Showcase
      String? artUrl = json['artworkUrl100'] as String?;
      if (artUrl != null) {
        artUrl = artUrl.replaceAll('100x100bb.jpg', '1000x1000bb.jpg');
      }

      final durationMs = (json['trackTimeMillis'] as num?)?.toInt() ?? 30000;

      return MusicTrack(
        id: 'itunes_$id',
        title: title,
        artist: artist,
        album: album,
        artUrl: artUrl,
        streamUrl: previewUrl,
        duration: const Duration(seconds: 30),
        source: TrackSource.itunesPreview,
        extraMetadata: {
          'genre': json['primaryGenreName'],
          'releaseDate': json['releaseDate'],
          'fullAlbumDurationMs': durationMs,
          'isPreview': true,
        },
      );
    } catch (e) {
      debugPrint('[DeezerItunesApiService] Parse iTunes error: $e');
      return null;
    }
  }
}
