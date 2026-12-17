import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/constants/app_constants.dart';
import '../../domain/models/music_track.dart';

class AudiusApiService {
  final Dio _dio;

  AudiusApiService({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: AppConstants.audiusBaseUrl,
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 10),
              headers: {'Accept': 'application/json'},
            ),
          );

  Future<List<MusicTrack>> getTrendingTracks({int limit = 25}) async {
    try {
      final response = await _dio.get(
        '/tracks/trending',
        queryParameters: {'app_name': AppConstants.audiusApp, 'limit': limit},
      );

      if (response.statusCode == 200 && response.data != null) {
        final data = response.data['data'] as List<dynamic>?;
        if (data != null) {
          return data
              .map((item) => _parseAudiusTrack(item as Map<String, dynamic>))
              .whereType<MusicTrack>()
              .toList();
        }
      }
    } catch (e) {
      debugPrint('[AudiusApiService] Error fetching trending tracks: $e');
    }
    return [];
  }

  Future<List<MusicTrack>> searchTracks(String query, {int limit = 20}) async {
    if (query.trim().isEmpty) return [];
    try {
      final response = await _dio.get(
        '/tracks/search',
        queryParameters: {
          'query': query,
          'app_name': AppConstants.audiusApp,
          'limit': limit,
        },
      );

      if (response.statusCode == 200 && response.data != null) {
        final data = response.data['data'] as List<dynamic>?;
        if (data != null) {
          return data
              .map((item) => _parseAudiusTrack(item as Map<String, dynamic>))
              .whereType<MusicTrack>()
              .toList();
        }
      }
    } catch (e) {
      debugPrint('[AudiusApiService] Error searching tracks: $e');
    }
    return [];
  }

  MusicTrack? _parseAudiusTrack(Map<String, dynamic> json) {
    try {
      final trackId = json['id']?.toString();
      if (trackId == null) return null;

      final title = json['title'] as String? ?? 'Untitled';
      final user = json['user'] as Map<String, dynamic>?;
      final artist = user?['name'] as String? ?? 'Unknown Artist';
      final durationSec = (json['duration'] as num?)?.toInt() ?? 180;

      // Extract high-res artwork if available
      String? artworkUrl;
      final artwork = json['artwork'] as Map<String, dynamic>?;
      if (artwork != null) {
        artworkUrl =
            artwork['1000x1000'] as String? ??
            artwork['480x480'] as String? ??
            artwork['150x150'] as String?;
      }

      // Extract direct signed stream URL from Audius response if present
      String? streamUrl;
      final streamObj = json['stream'] as Map<String, dynamic>?;
      if (streamObj != null && streamObj['url'] != null) {
        streamUrl = streamObj['url'] as String;
      }

      final numericTrackId = json['track_id']?.toString() ?? trackId;
      streamUrl ??=
          '${AppConstants.audiusBaseUrl}/tracks/$numericTrackId/stream?app_name=${AppConstants.audiusApp}';

      return MusicTrack(
        id: 'audius_$trackId',
        title: title,
        artist: artist,
        album: 'Audius Underground',
        artUrl: artworkUrl,
        streamUrl: streamUrl,
        duration: Duration(seconds: durationSec),
        source: TrackSource.audiusFull,
        extraMetadata: {
          'genre': json['genre'],
          'playCount': json['play_count'],
          'repostCount': json['repost_count'],
        },
      );
    } catch (e) {
      debugPrint('[AudiusApiService] Parse track error: $e');
      return null;
    }
  }
}
