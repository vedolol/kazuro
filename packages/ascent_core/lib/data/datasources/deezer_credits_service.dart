import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/constants/app_constants.dart';

typedef SongArtist = ({int? id, String name});

/// All the artists of Deezer songs (Deezer's search, chart, album and
/// playlist lists only name the main one).
///
/// Asks deezer.com's own web API, which answers for up to 100 songs in one
/// request (about 0.25 s) without an account; it needs the session cookie
/// and token from a first `deezer.getUserData` call. When that fails, the
/// public API is asked song by song, for a few songs at a time.
class DeezerCreditsService {
  final Dio _dio;

  DeezerCreditsService({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 10),
            ),
          );

  static const batchSize = 100;
  static const _gateway = 'https://www.deezer.com/ajax/gw-light.php';

  ({String token, String cookie})? _session;

  /// Artists by Deezer song id (main artist first). Songs it couldn't look
  /// up are left out.
  Future<Map<String, List<SongArtist>>> artistsFor(List<String> songIds) async {
    if (songIds.isEmpty) return const {};
    final viaWeb = await _viaWebApi(songIds);
    if (viaWeb != null) return viaWeb;
    return _viaPublicApi(songIds.take(12).toList());
  }

  Future<Map<String, List<SongArtist>>?> _viaWebApi(List<String> ids) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final session = _session ??= await _startSession();
        if (session == null) return null;
        final res = await _dio.post<Map<String, dynamic>>(
          _gateway,
          queryParameters: _query('song.getListData', session.token),
          data: {'sng_ids': ids},
          options: Options(headers: {'Cookie': session.cookie}),
        );
        final error = res.data?['error'];
        if (error is Map && error.isNotEmpty) {
          // An expired session; a new one is started once
          _session = null;
          debugPrint('[DeezerCredits] $error');
          continue;
        }
        return parseWebSongs(res.data ?? const {});
      } catch (e) {
        debugPrint('[DeezerCredits] Web API failed: $e');
        _session = null;
        return null;
      }
    }
    return null;
  }

  Future<({String token, String cookie})?> _startSession() async {
    final res = await _dio.post<Map<String, dynamic>>(
      _gateway,
      queryParameters: _query('deezer.getUserData', ''),
      data: const {},
    );
    final token = (res.data?['results'] as Map?)?['checkForm'];
    final cookies = res.headers.map['set-cookie'] ?? const [];
    if (token is! String || token.isEmpty || cookies.isEmpty) return null;
    return (
      token: token,
      cookie: cookies.map((c) => c.split(';').first).join('; '),
    );
  }

  static Map<String, Object> _query(String method, String token) => {
    'method': method,
    'input': 3,
    'api_version': '1.0',
    'api_token': token,
  };

  @visibleForTesting
  static Map<String, List<SongArtist>> parseWebSongs(
    Map<String, dynamic> response,
  ) {
    final songs = <String, List<SongArtist>>{};
    final data = (response['results'] as Map?)?['data'];
    for (final song in data is List ? data : const []) {
      if (song is! Map) continue;
      final id = song['SNG_ID']?.toString();
      final artists = <SongArtist>[
        for (final artist in song['ARTISTS'] as List? ?? const [])
          if (artist is Map && artist['ART_NAME'] is String)
            (
              id: int.tryParse('${artist['ART_ID']}'),
              name: artist['ART_NAME'] as String,
            ),
      ];
      if (id != null && artists.isNotEmpty) songs[id] = _unique(artists);
    }
    return songs;
  }

  /// The "contributors" of a public-API song (only `/track/{id}` and
  /// `/artist/{id}/top` include them).
  static List<SongArtist> contributorsOf(Map<String, dynamic> json) {
    return _unique([
      for (final artist in json['contributors'] as List? ?? const [])
        if (artist is Map && artist['name'] is String)
          (id: (artist['id'] as num?)?.toInt(), name: artist['name'] as String),
    ]);
  }

  static List<SongArtist> _unique(List<SongArtist> artists) {
    final seen = <String>{};
    return [
      for (final artist in artists)
        if (seen.add(artist.name.toLowerCase())) artist,
    ];
  }

  Future<Map<String, List<SongArtist>>> _viaPublicApi(List<String> ids) async {
    final songs = <String, List<SongArtist>>{};
    // Deezer allows 50 requests per 5 seconds
    for (var i = 0; i < ids.length; i += 4) {
      await Future.wait([
        for (final id in ids.skip(i).take(4))
          () async {
            try {
              final res = await _dio.get<Map<String, dynamic>>(
                '${AppConstants.deezerBaseUrl}/track/$id',
              );
              final artists = contributorsOf(res.data ?? const {});
              if (artists.isNotEmpty) songs[id] = artists;
            } catch (_) {}
          }(),
      ]);
    }
    return songs;
  }
}
