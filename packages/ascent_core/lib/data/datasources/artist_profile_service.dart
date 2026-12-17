import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../domain/models/artist_profile.dart';
import '../../domain/models/music_track.dart';
import 'deezer_itunes_api_service.dart';

/// Builds an artist's page from several free sources:
///
/// * Deezer: photo, fans, top songs, albums, similar artists
/// * MusicBrainz (matched through the artist's Deezer link): where they're
///   from, when they started, genres, and their Spotify / Wikipedia pages
/// * Spotify's public page: monthly listeners
/// * Wikipedia: a short bio
class ArtistProfileService {
  final DeezerItunesApiService _deezer;
  final Dio _dio;

  ArtistProfileService({DeezerItunesApiService? deezer, Dio? dio})
    : _deezer = deezer ?? DeezerItunesApiService(),
      _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 10),
            ),
          );

  /// MusicBrainz asks clients to identify themselves.
  static const _mbUserAgent = 'Kazuro/1.0 ( https://music.kazuro.lol )';

  /// The Deezer artist for [name], when a song doesn't carry its artist id.
  Future<ArtistSummary?> findArtist(String name) async {
    final data = await _deezer.getJson(
      '/search/artist',
      query: {'q': name, 'limit': 5},
    );
    final results = [
      for (final item in (data?['data'] as List? ?? const []))
        if (item is Map<String, dynamic>) ArtistSummary.fromDeezer(item),
    ];
    if (results.isEmpty) return null;
    final wanted = _norm(name);
    // Deezer has duplicate profiles with the same name and a few fans;
    // the real artist is the most followed one
    final exact = results.where((a) => _norm(a.name) == wanted).toList()
      ..sort((a, b) => (b.fans ?? 0).compareTo(a.fans ?? 0));
    return exact.firstOrNull ?? results.first;
  }

  /// Search results' best artist match for [query], only when the query is
  /// that artist's name.
  Future<ArtistSummary?> artistMatchingQuery(String query) async {
    final artist = await findArtist(query);
    if (artist == null) return null;
    String bare(String s) => _norm(s).replaceFirst(RegExp(r'^the '), '');
    return bare(artist.name) == bare(query) ? artist : null;
  }

  /// The basic profile (Deezer only), quick to load.
  Future<ArtistProfile?> loadProfile(int deezerId) async {
    final results = await Future.wait([
      _deezer.getJson('/artist/$deezerId'),
      _deezer.getTrackList('/artist/$deezerId/top', query: {'limit': 10}),
      _deezer.getJson('/artist/$deezerId/albums', query: {'limit': 100}),
      loadRelatedArtists(deezerId),
    ]);
    final artist = results[0] as Map<String, dynamic>?;
    if (artist == null) return null;
    final albums = [
      for (final item
          in ((results[2] as Map<String, dynamic>?)?['data'] as List? ??
              const []))
        if (item is Map<String, dynamic>) ArtistAlbum.fromDeezer(item),
    ]..sort((a, b) => (b.releaseDate ?? '').compareTo(a.releaseDate ?? ''));
    return ArtistProfile(
      deezerId: deezerId,
      name: artist['name'] as String? ?? '',
      pictureUrl:
          artist['picture_xl'] as String? ?? artist['picture_big'] as String?,
      deezerFans: (artist['nb_fan'] as num?)?.toInt(),
      albumCount: (artist['nb_album'] as num?)?.toInt(),
      topTracks: results[1] as List<MusicTrack>,
      albums: albums,
      related: [for (final artist in results[3] as List<ArtistSummary>) artist],
    );
  }

  /// A lightweight relationship lookup used to grow the interactive map
  /// without loading every neighbor's tracks and albums.
  Future<List<ArtistSummary>> loadRelatedArtists(
    int deezerId, {
    int limit = 12,
  }) async {
    final data = await _deezer.getJson(
      '/artist/$deezerId/related',
      query: {'limit': limit},
    );
    return [
      for (final item in (data?['data'] as List? ?? const []))
        if (item is Map<String, dynamic>) ArtistSummary.fromDeezer(item),
    ];
  }

  /// Stats and bio from MusicBrainz, Spotify and Wikipedia (slower; any of
  /// them may be missing).
  Future<ArtistDetails> loadDetails(int deezerId, String name) async {
    final mb = await _musicBrainzArtist(deezerId, name);
    if (mb == null) return const ArtistDetails();

    final links = <String, String>{};
    for (final rel in (mb['relations'] as List? ?? const [])) {
      if (rel is! Map) continue;
      final url = (rel['url'] as Map?)?['resource'] as String?;
      final type = rel['type'] as String?;
      if (url == null || type == null) continue;
      if (url.contains('open.spotify.com/artist/')) {
        links['spotify'] ??= url;
      } else if (url.contains('wikidata.org/wiki/')) {
        links['wikidata'] ??= url;
      } else if (type == 'official homepage') {
        links['website'] ??= url;
      } else if (url.contains('instagram.com/')) {
        links['instagram'] ??= url;
      } else if (url.contains('youtube.com/')) {
        links['youtube'] ??= url;
      }
    }

    final extras = await Future.wait([
      links['spotify'] == null
          ? Future.value(null)
          : _spotifyMonthlyListeners(links['spotify']!),
      links['wikidata'] == null
          ? Future.value(null)
          : _wikipediaSummary(links['wikidata']!),
    ]);
    final wiki = extras[1] as ({String text, String url})?;

    final genres =
        [
          for (final g in (mb['genres'] as List? ?? const []))
            if (g is Map && (g['count'] as num? ?? 0) > 0) g,
        ]..sort(
          (a, b) =>
              ((b['count'] as num?) ?? 0).compareTo((a['count'] as num?) ?? 0),
        );

    return ArtistDetails(
      monthlyListeners: extras[0] as String?,
      spotifyUrl: links['spotify'],
      type: mb['type'] as String?,
      area:
          (mb['area'] as Map?)?['name'] as String? ??
          (mb['begin-area'] as Map?)?['name'] as String?,
      beginYear: _year((mb['life-span'] as Map?)?['begin'] as String?),
      endYear: _year((mb['life-span'] as Map?)?['end'] as String?),
      genres: [for (final g in genres.take(5)) g['name'] as String],
      bio: wiki?.text,
      wikipediaUrl: wiki?.url,
      website: links['website'],
      instagram: links['instagram'],
    );
  }

  /// The MusicBrainz artist linked to this Deezer artist; failing that, one
  /// whose name matches exactly and that isn't linked to another Deezer
  /// artist (so a namesake isn't shown).
  Future<Map<String, dynamic>?> _musicBrainzArtist(
    int deezerId,
    String name,
  ) async {
    String? mbid;
    final byLink = await _musicBrainz('/url', {
      'resource': 'https://www.deezer.com/artist/$deezerId',
      'inc': 'artist-rels',
    });
    for (final rel in (byLink?['relations'] as List? ?? const [])) {
      final artist = (rel as Map?)?['artist'] as Map?;
      if (artist?['id'] is String) {
        mbid = artist!['id'] as String;
        break;
      }
    }

    var nameMatch = false;
    if (mbid == null) {
      final search = await _musicBrainz('/artist', {
        'query': 'artist:"${name.replaceAll('"', '')}"',
        'limit': '3',
      });
      for (final a in (search?['artists'] as List? ?? const [])) {
        if (a is Map &&
            (a['score'] as num? ?? 0) >= 100 &&
            _norm(a['name'] as String? ?? '') == _norm(name)) {
          mbid = a['id'] as String?;
          nameMatch = true;
          break;
        }
      }
    }
    if (mbid == null) return null;

    final artist = await _musicBrainz('/artist/$mbid', {
      'inc': 'url-rels+genres',
    });
    if (artist == null) return null;
    if (nameMatch) {
      for (final rel in (artist['relations'] as List? ?? const [])) {
        final url = ((rel as Map?)?['url'] as Map?)?['resource'] as String?;
        if (url != null &&
            url.contains('deezer.com/artist/') &&
            !url.endsWith('/$deezerId')) {
          return null; // a different artist with the same name
        }
      }
    }
    return artist;
  }

  /// MusicBrainz allows one request per second; one retry when it's busy.
  Future<Map<String, dynamic>?> _musicBrainz(
    String path,
    Map<String, String> query,
  ) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final res = await _dio.get<Map<String, dynamic>>(
          'https://musicbrainz.org/ws/2$path',
          queryParameters: {...query, 'fmt': 'json'},
          options: Options(headers: {'User-Agent': _mbUserAgent}),
        );
        return res.data;
      } on DioException catch (e) {
        final status = e.response?.statusCode;
        if (status == 404) return null;
        if (status != 503 || attempt == 1) {
          debugPrint('[ArtistProfile] MusicBrainz $path: ${e.message}');
          return null;
        }
        await Future<void>.delayed(const Duration(milliseconds: 1200));
      }
    }
    return null;
  }

  /// Spotify's page shows "Artist · 5.1M monthly listeners." in its link
  /// preview, which it serves to link-preview crawlers without JavaScript.
  Future<String?> _spotifyMonthlyListeners(String artistUrl) async {
    try {
      final res = await _dio.get<String>(
        artistUrl,
        options: Options(
          responseType: ResponseType.plain,
          headers: {'User-Agent': 'facebookexternalhit/1.1'},
        ),
      );
      return parseMonthlyListeners(res.data ?? '');
    } catch (e) {
      debugPrint('[ArtistProfile] Spotify: $e');
      return null;
    }
  }

  @visibleForTesting
  static String? parseMonthlyListeners(String html) {
    final match = RegExp(
      r'([\d.,]+\s*[KMB]?)\s+monthly listeners',
      caseSensitive: false,
    ).firstMatch(html);
    return match?.group(1)?.replaceAll(' ', '');
  }

  /// The English Wikipedia summary of the artist's Wikidata item.
  Future<({String text, String url})?> _wikipediaSummary(
    String wikidataUrl,
  ) async {
    try {
      final id = wikidataUrl.split('/').last;
      final entity = await _dio.get<Map<String, dynamic>>(
        'https://www.wikidata.org/w/api.php',
        queryParameters: {
          'action': 'wbgetentities',
          'ids': id,
          'props': 'sitelinks',
          'sitefilter': 'enwiki',
          'format': 'json',
        },
      );
      final title =
          (((entity.data?['entities'] as Map?)?[id] as Map?)?['sitelinks']
                  as Map?)?['enwiki']?['title']
              as String?;
      if (title == null) return null;
      final summary = await _dio.get<Map<String, dynamic>>(
        'https://en.wikipedia.org/api/rest_v1/page/summary/'
        '${Uri.encodeComponent(title.replaceAll(' ', '_'))}',
        options: Options(headers: {'Api-User-Agent': _mbUserAgent}),
      );
      final text = summary.data?['extract'] as String?;
      if (text == null || text.trim().isEmpty) return null;
      final url =
          ((summary.data?['content_urls'] as Map?)?['desktop'] as Map?)?['page']
              as String? ??
          'https://en.wikipedia.org/wiki/${Uri.encodeComponent(title)}';
      return (text: text.trim(), url: url);
    } catch (e) {
      debugPrint('[ArtistProfile] Wikipedia: $e');
      return null;
    }
  }

  static int? _year(String? date) => date == null || date.length < 4
      ? null
      : int.tryParse(date.substring(0, 4));

  static String _norm(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();
}
