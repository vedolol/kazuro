import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../domain/models/artist_profile.dart';
import '../../domain/models/music_track.dart';
import 'deezer_itunes_api_service.dart';
import 'youtube_audio_service.dart';

/// Albums, new releases and song credits.
///
/// * Deezer: albums and their songs, new releases, label / BPM / ISRC
/// * MusicBrainz (looked up by ISRC): writers, producers and other credits
class DiscoveryService {
  final DeezerItunesApiService _deezer;
  final Dio _dio;

  DiscoveryService({DeezerItunesApiService? deezer, Dio? dio})
    : _deezer = deezer ?? DeezerItunesApiService(),
      _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 12),
            ),
          );

  static const _mbUserAgent = 'Kazuro/1.0 ( https://music.kazuro.lol )';

  // ---------------------------------------------------------------------------
  // Albums

  Future<AlbumDetails?> loadAlbum(int albumId) async {
    final data = await _deezer.getJson('/album/$albumId');
    if (data == null) return null;
    final cover = data['cover_xl'] as String? ?? data['cover_big'] as String?;
    final title = data['title'] as String? ?? '';
    final artist = data['artist'] as Map?;
    final tracks = await _deezer.getTrackList(
      '/album/$albumId/tracks',
      query: {'limit': 200},
    );
    return AlbumDetails(
      deezerId: albumId,
      title: title,
      coverUrl: cover,
      artistName: artist?['name'] as String? ?? '',
      artistId: (artist?['id'] as num?)?.toInt(),
      releaseDate: data['release_date'] as String?,
      label: data['label'] as String?,
      type: data['record_type'] as String? ?? 'album',
      fans: (data['fans'] as num?)?.toInt(),
      genres: [
        for (final g
            in ((data['genres'] as Map?)?['data'] as List? ?? const []))
          if (g is Map && g['name'] is String) g['name'] as String,
      ],
      // The album's songs don't carry its title, cover or id
      tracks: [
        for (final t in tracks)
          t.copyWith(
            album: title,
            artUrl: t.artUrl ?? cover,
            extraMetadata: {...?t.extraMetadata, 'deezerAlbumId': albumId},
          ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // New releases

  /// Releases from the last [within] by [artists] (Deezer ids), newest
  /// first.
  Future<List<NewRelease>> newReleases(
    List<({int id, String name})> artists, {
    Duration within = const Duration(days: 120),
  }) async {
    final cutoff = DateTime.now().subtract(within);
    final results = await Future.wait(
      artists.map((artist) async {
        final data = await _deezer.getJson(
          '/artist/${artist.id}/albums',
          query: {'limit': 15},
        );
        return [
          for (final item in (data?['data'] as List? ?? const []))
            if (item is Map<String, dynamic>)
              NewRelease(
                album: ArtistAlbum.fromDeezer(item),
                artistName: artist.name,
              ),
        ];
      }),
    );
    final seen = <int>{};
    final releases = [
      for (final list in results)
        for (final r in list)
          if (_isRecent(r.album.releaseDate, cutoff) &&
              seen.add(r.album.deezerId))
            r,
    ]..sort((a, b) => b.album.releaseDate!.compareTo(a.album.releaseDate!));
    return releases;
  }

  static bool _isRecent(String? date, DateTime cutoff) {
    final parsed = date == null ? null : DateTime.tryParse(date);
    return parsed != null &&
        parsed.isAfter(cutoff) &&
        !parsed.isAfter(DateTime.now().add(const Duration(days: 1)));
  }

  /// The Deezer id of the artist called [name] (the most followed one when
  /// several share the name).
  Future<int?> artistIdFor(String name) async {
    final data = await _deezer.getJson(
      '/search/artist',
      query: {'q': name, 'limit': 10},
    );
    final wanted = name.toLowerCase().trim();
    final matches =
        [
          for (final a in (data?['data'] as List? ?? const []).whereType<Map>())
            if ((a['name'] as String? ?? '').toLowerCase().trim() == wanted) a,
        ]..sort(
          (a, b) => ((b['nb_fan'] as num?) ?? 0).compareTo(
            (a['nb_fan'] as num?) ?? 0,
          ),
        );
    return matches.isEmpty ? null : (matches.first['id'] as num?)?.toInt();
  }

  // ---------------------------------------------------------------------------
  // Credits

  /// Writers, producers and other credits for [track], plus label, release
  /// date and tempo.
  Future<SongCredits> credits(MusicTrack track) async {
    final deezerId = await _deezerTrackId(track);
    final details = deezerId == null
        ? null
        : await _deezer.getJson('/track/$deezerId');

    final roles = <String, List<String>>{};
    void add(String role, String name) {
      final list = roles.putIfAbsent(role, () => []);
      if (name.trim().isNotEmpty && !list.contains(name)) list.add(name);
    }

    // Performers from Deezer (main and featured artists)
    for (final c in (details?['contributors'] as List? ?? const [])) {
      if (c is! Map || c['name'] is! String) continue;
      add(
        (c['role'] as String?) == 'Featured' ? 'Featuring' : 'Performed by',
        c['name'] as String,
      );
    }
    if (roles.isEmpty) add('Performed by', track.artist);

    final isrc = details?['isrc'] as String?;
    if (isrc != null && isrc.isNotEmpty) {
      for (final (role, name) in await _musicBrainzCredits(isrc)) {
        add(role, name);
      }
    }

    String? label;
    final albumId = ((details?['album'] as Map?)?['id'] as num?)?.toInt();
    if (albumId != null) {
      label = (await _deezer.getJson('/album/$albumId'))?['label'] as String?;
    }
    final bpm = (details?['bpm'] as num?)?.toDouble();
    return SongCredits(
      roles: roles,
      label: label,
      releaseDate: details?['release_date'] as String?,
      bpm: bpm == null || bpm <= 0 ? null : bpm,
      isrc: isrc,
    );
  }

  /// The Deezer song for [track]: its own id, or a search by artist and
  /// title for songs from elsewhere (YouTube, Audius).
  Future<int?> _deezerTrackId(MusicTrack track) async {
    if (track.id.startsWith('deezer_')) {
      return int.tryParse(track.id.substring(7));
    }
    if (track.source == TrackSource.localFile) return null;
    final matches = await _deezer.searchDeezer(
      '${track.artist} ${track.title}',
      limit: 5,
    );
    for (final m in matches) {
      if (YoutubeAudioService.catalogMatch(
        foundTitle: m.title,
        foundDuration: m.duration,
        title: track.title,
        duration: track.duration,
        tolerance: const Duration(seconds: 6),
      )) {
        return int.tryParse(m.id.replaceFirst('deezer_', ''));
      }
    }
    return null;
  }

  static const _roleNames = {
    'composer': 'Written by',
    'lyricist': 'Written by',
    'writer': 'Written by',
    'librettist': 'Written by',
    'producer': 'Produced by',
    'co-producer': 'Produced by',
    'executive producer': 'Executive producer',
    'mix': 'Mixed by',
    'mastering': 'Mastered by',
    'recording': 'Recorded by',
    'engineer': 'Engineered by',
    'audio': 'Engineered by',
    'arranger': 'Arranged by',
    'programming': 'Programming',
    'vocal': 'Vocals',
    'instrument': 'Musicians',
    'performer': 'Musicians',
  };

  Future<List<(String, String)>> _musicBrainzCredits(String isrc) async {
    final lookup = await _musicBrainz('/isrc/$isrc', {});
    final recordings = lookup?['recordings'] as List? ?? const [];
    if (recordings.isEmpty) return const [];
    final id = (recordings.first as Map)['id'] as String?;
    if (id == null) return const [];
    final recording = await _musicBrainz('/recording/$id', {
      'inc': 'artist-rels+work-rels+work-level-rels',
    });
    final credits = <(String, String)>[];
    void collect(List<dynamic>? relations) {
      for (final rel in relations ?? const []) {
        if (rel is! Map) continue;
        final name = (rel['artist'] as Map?)?['name'] as String?;
        final role = _roleNames[rel['type'] as String? ?? ''];
        if (name != null && role != null) {
          final attributes = (rel['attributes'] as List?)?.whereType<String>();
          // "instrument" credits name the instrument: "guitar", "drums"...
          credits.add((
            role == 'Musicians' && attributes != null && attributes.isNotEmpty
                ? 'Musicians'
                : role,
            role == 'Musicians' && attributes != null && attributes.isNotEmpty
                ? '$name (${attributes.join(', ')})'
                : name,
          ));
        }
      }
    }

    collect(recording?['relations'] as List?);
    for (final rel in (recording?['relations'] as List? ?? const [])) {
      final work = (rel as Map?)?['work'] as Map?;
      collect(work?['relations'] as List?);
    }
    return credits;
  }

  /// MusicBrainz allows about one request per second.
  static DateTime _lastMusicBrainz = DateTime.fromMillisecondsSinceEpoch(0);

  Future<Map<String, dynamic>?> _musicBrainz(
    String path,
    Map<String, String> query,
  ) async {
    final wait = _lastMusicBrainz
        .add(const Duration(milliseconds: 1100))
        .difference(DateTime.now());
    _lastMusicBrainz = DateTime.now().add(
      wait.isNegative ? Duration.zero : wait,
    );
    if (!wait.isNegative) await Future<void>.delayed(wait);
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final res = await _dio.get<Map<String, dynamic>>(
          'https://musicbrainz.org/ws/2$path',
          queryParameters: {...query, 'fmt': 'json'},
          options: Options(headers: {'User-Agent': _mbUserAgent}),
        );
        return res.data;
      } on DioException catch (e) {
        // 503 = too many requests right now; wait and try again
        if (e.response?.statusCode != 503 || attempt == 2) {
          debugPrint('[Discovery] MusicBrainz $path: ${e.message}');
          return null;
        }
        await Future<void>.delayed(
          Duration(milliseconds: 1200 * (attempt + 1)),
        );
      }
    }
    return null;
  }
}
