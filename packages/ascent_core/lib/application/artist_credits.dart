import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/datasources/deezer_credits_service.dart';
import '../domain/models/music_track.dart';

export '../data/datasources/deezer_credits_service.dart' show SongArtist;

/// Every artist of the songs on screen (track id -> artists, main first).
/// Deezer's lists only name a song's main artist, so the rest are looked up
/// in batches as songs are shown, and kept between runs.
class ArtistCreditsController
    extends StateNotifier<Map<String, List<SongArtist>>> {
  static const _prefKey = 'ascent_song_artists_v1';
  static const _keep = 5000;

  final DeezerCreditsService _service;
  late final Future<void> _ready;
  SharedPreferences? _prefs;

  final Set<String> _pending = {};

  /// Looked up in this run already (found or not), so never asked again.
  final Set<String> _asked = {};
  Timer? _timer;
  Timer? _saveTimer;
  bool _fetching = false;

  /// After a failed lookup (e.g. offline), when to try again.
  DateTime _retryAfter = DateTime.fromMillisecondsSinceEpoch(0);

  ArtistCreditsController({DeezerCreditsService? service})
    : _service = service ?? DeezerCreditsService(),
      super(const {}) {
    _ready = _load();
  }

  Future<void> _load() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      final raw = jsonDecode(_prefs!.getString(_prefKey) ?? '{}') as Map;
      final saved = <String, List<SongArtist>>{
        for (final entry in raw.entries)
          entry.key as String: [
            for (final artist in entry.value as List)
              (
                id: ((artist as List)[0] as num?)?.toInt(),
                name: artist[1] as String,
              ),
          ],
      };
      if (mounted) state = {...saved, ...state};
    } catch (_) {}
  }

  /// Looks up [track]'s artists unless they're known. Doesn't change the
  /// state right away, so widgets can call it while building.
  void request(MusicTrack track) {
    if (_deezerSongId(track) == null ||
        state.containsKey(track.id) ||
        _asked.contains(track.id) ||
        artistsInMetadata(track) != null ||
        DateTime.now().isBefore(_retryAfter)) {
      return;
    }
    _pending.add(track.id);
    _timer ??= Timer(const Duration(milliseconds: 150), _fetch);
  }

  Future<void> _fetch() async {
    _timer = null;
    if (_fetching) return;
    _fetching = true;
    try {
      await _ready;
      while (mounted) {
        _pending.removeWhere(state.containsKey);
        final batch = _pending.take(DeezerCreditsService.batchSize).toList();
        if (batch.isEmpty) break;
        _pending.removeAll(batch);
        _asked.addAll(batch);
        final found = await _service.artistsFor([
          for (final id in batch) id.substring('deezer_'.length),
        ]);
        if (!mounted) return;
        if (found.isEmpty) {
          // Most likely offline: these may be asked for again in a while
          _asked.removeAll(batch);
          _pending.clear();
          _retryAfter = DateTime.now().add(const Duration(seconds: 30));
          break;
        }
        state = {
          ...state,
          for (final entry in found.entries) 'deezer_${entry.key}': entry.value,
        };
        _scheduleSave();
      }
    } finally {
      _fetching = false;
    }
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), () {
      final entries = state.entries.toList();
      final kept = entries.skip(
        entries.length > _keep ? entries.length - _keep : 0,
      );
      _prefs?.setString(
        _prefKey,
        jsonEncode({
          for (final entry in kept)
            entry.key: [
              for (final artist in entry.value) [artist.id, artist.name],
            ],
        }),
      );
    });
  }

  static String? _deezerSongId(MusicTrack track) {
    if (!track.id.startsWith('deezer_')) return null;
    final id = track.id.substring('deezer_'.length);
    return int.tryParse(id) == null ? null : id;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _saveTimer?.cancel();
    super.dispose();
  }
}

final artistCreditsProvider =
    StateNotifierProvider<
      ArtistCreditsController,
      Map<String, List<SongArtist>>
    >((ref) => ArtistCreditsController());

/// Artists a track brought along (Deezer's single-song and top-songs
/// answers list them), or null.
List<SongArtist>? artistsInMetadata(MusicTrack track) {
  final raw = track.extraMetadata?['artists'];
  if (raw is! List || raw.isEmpty) return null;
  final artists = <SongArtist>[
    for (final artist in raw)
      if (artist is List && artist.length == 2 && artist[1] is String)
        (id: (artist[0] as num?)?.toInt(), name: artist[1] as String),
  ];
  return artists.isEmpty ? null : artists;
}

/// [track]'s artists from [credits] or the track itself; just its (main)
/// artist when nothing more is known.
List<SongArtist> artistsOf(
  MusicTrack track,
  Map<String, List<SongArtist>> credits,
) {
  final known = credits[track.id] ?? artistsInMetadata(track);
  if (known != null) return known;
  final id = track.extraMetadata?['deezerArtistId'];
  return [
    (
      id: id is num ? id.toInt() : int.tryParse('${id ?? ''}'),
      name: track.artist,
    ),
  ];
}

/// "A, B, C": all of [track]'s artists, from [credits] or the track.
String artistNamesOf(MusicTrack track, Map<String, List<SongArtist>> credits) =>
    artistsOf(track, credits).map((artist) => artist.name).join(', ');

/// [track]'s artists for a widget to show, looked up if they aren't known
/// yet (the widget rebuilds when they arrive). Call from `build`.
List<SongArtist> watchArtists(WidgetRef ref, MusicTrack track) {
  final known = ref.watch(artistCreditsProvider.select((c) => c[track.id]));
  if (known != null) return known;
  ref.read(artistCreditsProvider.notifier).request(track);
  return artistsOf(track, const {});
}

/// "A, B, C" for a widget to show; see [watchArtists].
String watchArtistNames(WidgetRef ref, MusicTrack track) =>
    watchArtists(ref, track).map((artist) => artist.name).join(', ');
