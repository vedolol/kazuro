import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/datasources/deezer_itunes_api_service.dart';
import '../domain/models/music_track.dart';
import 'library_controller.dart';

/// Songs that fit a set of songs (a playlist, Liked songs): Deezer's artist
/// radio for the artists the set has most, minus songs already in it.
class RecommendationService {
  final DeezerItunesApiService _deezer;

  /// Results per set of songs, so pages and autoplay share one lookup.
  final Map<String, Future<List<MusicTrack>>> _cache = {};
  final Map<String, int> _artistIds = {};

  RecommendationService({DeezerItunesApiService? deezer})
    : _deezer = deezer ?? DeezerItunesApiService();

  static String _key(List<MusicTrack> tracks, int round) =>
      '$round:${tracks.map((t) => t.id).join(',')}';

  /// Up to [limit] recommendations for [tracks]. [round] > 0 gives a
  /// different selection (for "refresh").
  Future<List<MusicTrack>> forTracks(
    List<MusicTrack> tracks, {
    int limit = 20,
    int round = 0,
  }) {
    if (tracks.isEmpty) return Future.value(const []);
    final key = _key(tracks, round);
    return _cache[key] ??= _build(tracks, limit, round).then(
      (r) {
        if (r.isEmpty) _cache.remove(key); // try again next time
        return r;
      },
      onError: (Object e) {
        _cache.remove(key);
        return <MusicTrack>[];
      },
    );
  }

  static String firstArtist(String artist) => artist
      .split(RegExp(r',|&| feat\.? | ft\.? | x | with ', caseSensitive: false))
      .first
      .trim();

  static String _norm(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'\s*[\(\[].*?[\)\]]'), '')
      .replaceAll(RegExp(r'\s+-\s+.*$'), '')
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();

  static String _songKey(MusicTrack t) =>
      '${_norm(firstArtist(t.artist))}|${_norm(t.title)}';

  /// The artists to base recommendations on: the most frequent first, and
  /// a different mix on later rounds.
  @visibleForTesting
  static List<({String name, MusicTrack sample})> seedArtists(
    List<MusicTrack> tracks, {
    int count = 5,
    int round = 0,
  }) {
    final counts = <String, int>{};
    final samples = <String, MusicTrack>{};
    for (final t in tracks) {
      final name = firstArtist(t.artist);
      if (name.isEmpty) continue;
      final key = name.toLowerCase();
      counts[key] = (counts[key] ?? 0) + 1;
      samples.putIfAbsent(key, () => t);
    }
    final ranked = counts.keys.toList()
      ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    if (ranked.isEmpty) return const [];
    // Later rounds rotate through the less frequent artists too
    final start = (round * count) % ranked.length;
    final picked = [
      for (var i = 0; i < math.min(count, ranked.length); i++)
        ranked[(start + i) % ranked.length],
    ];
    return [
      for (final k in picked)
        (name: firstArtist(samples[k]!.artist), sample: samples[k]!),
    ];
  }

  Future<int?> _artistIdFor(String name, MusicTrack sample) async {
    final known = _artistIds[name.toLowerCase()];
    if (known != null) return known;
    int? id = (sample.extraMetadata?['deezerArtistId'] as num?)?.toInt();
    if (id == null && sample.id.startsWith('deezer_')) {
      final track = await _deezer.getJson('/track/${sample.id.substring(7)}');
      id = ((track?['artist'] as Map?)?['id'] as num?)?.toInt();
    }
    if (id == null) {
      // Several artists can share a name; the real one has the most fans
      final found = await _deezer.getJson(
        '/search/artist',
        query: {'q': name, 'limit': 10},
      );
      final matches =
          [
            for (final a
                in (found?['data'] as List? ?? const []).whereType<Map>())
              if ((a['name'] as String? ?? '').toLowerCase() ==
                  name.toLowerCase())
                a,
          ]..sort(
            (a, b) => ((b['nb_fan'] as num?) ?? 0).compareTo(
              (a['nb_fan'] as num?) ?? 0,
            ),
          );
      id = matches.isEmpty ? null : (matches.first['id'] as num?)?.toInt();
    }
    if (id != null) _artistIds[name.toLowerCase()] = id;
    return id;
  }

  Future<List<MusicTrack>> _build(
    List<MusicTrack> tracks,
    int limit,
    int round,
  ) async {
    final seeds = seedArtists(tracks, round: round);
    final lists = await Future.wait([
      for (final seed in seeds)
        () async {
          final id = await _artistIdFor(seed.name, seed.sample);
          if (id == null) return const <MusicTrack>[];
          // Radio is Deezer's own mix of this artist and similar ones
          return _deezer.getTrackList(
            '/artist/$id/radio',
            query: {'limit': 25},
          );
        }(),
    ]);
    return mergeRecommendations(
      lists,
      exclude: tracks,
      limit: limit,
      round: round,
    );
  }

  /// Interleaves the per-artist lists, leaving out songs already in
  /// [exclude] and allowing at most two songs per artist.
  @visibleForTesting
  static List<MusicTrack> mergeRecommendations(
    List<List<MusicTrack>> lists, {
    required List<MusicTrack> exclude,
    int limit = 20,
    int round = 0,
  }) {
    final seenIds = {for (final t in exclude) t.id};
    final seenSongs = {for (final t in exclude) _songKey(t)};
    final perArtist = <String, int>{};
    final out = <MusicTrack>[];
    // Later rounds start further into each list
    final offset = (round * 3) % 15;
    final longest = lists.fold<int>(0, (m, l) => l.length > m ? l.length : m);
    for (var i = 0; i < longest && out.length < limit; i++) {
      for (final list in lists) {
        if (out.length >= limit) break;
        final j = i + offset;
        if (j >= list.length) continue;
        final t = list[j];
        final artist = _norm(firstArtist(t.artist));
        if (seenIds.contains(t.id) || seenSongs.contains(_songKey(t))) continue;
        if ((perArtist[artist] ?? 0) >= 2) continue;
        seenIds.add(t.id);
        seenSongs.add(_songKey(t));
        perArtist[artist] = (perArtist[artist] ?? 0) + 1;
        out.add(t);
      }
    }
    return out;
  }
}

final recommendationServiceProvider = Provider<RecommendationService>(
  (ref) => RecommendationService(),
);

/// The songs of a play source: 'liked' or `playlist:<id>`.
List<MusicTrack> tracksOfSource(LibraryState library, String source) {
  if (source == 'liked') return library.likedTracks;
  if (source.startsWith('playlist:')) {
    final id = source.substring('playlist:'.length);
    return library.playlists.where((p) => p.id == id).firstOrNull?.tracks ??
        const [];
  }
  return const [];
}

/// Which refresh round each source's recommendations are on.
final recommendationRoundProvider = StateProvider.family<int, String>(
  (ref, source) => 0,
);

/// Recommendations shown under a playlist (or Liked songs), without hidden
/// songs.
final recommendationsProvider = FutureProvider.autoDispose
    .family<List<MusicTrack>, String>((ref, source) async {
      final round = ref.watch(recommendationRoundProvider(source));
      final tracks = ref.watch(
        libraryControllerProvider.select((s) => tracksOfSource(s, source)),
      );
      final found = await ref
          .read(recommendationServiceProvider)
          .forTracks(tracks, round: round);
      final library = ref.read(libraryControllerProvider);
      return library.withoutHidden(found);
    });
