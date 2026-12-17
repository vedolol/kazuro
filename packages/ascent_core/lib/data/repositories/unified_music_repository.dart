import 'package:flutter/foundation.dart';

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/models/lyric_models.dart';
import '../../domain/models/music_track.dart';
import '../../domain/models/playlist.dart';
import '../../domain/repositories/i_music_repository.dart';
import '../datasources/audius_api_service.dart';
import '../datasources/deezer_itunes_api_service.dart';
import '../datasources/local_audio_service.dart';
import '../datasources/kugou_lyrics_service.dart';
import '../datasources/lrclib_lyrics_service.dart';
import '../datasources/netease_lyrics_service.dart';
import '../datasources/youtube_audio_service.dart';

class UnifiedMusicRepository implements IMusicRepository {
  final AudiusApiService _audius;
  final DeezerItunesApiService _deezerItunes;
  final LrclibLyricsService _lrclib;
  final KugouLyricsService _kugou = KugouLyricsService();
  final NeteaseLyricsService _netease = NeteaseLyricsService();
  final LocalAudioService _localAudio;
  final YoutubeAudioService _youtube;

  static const _keyLikedTracks = 'ascent_liked_tracks_v2';
  static const _keyPlaylists = 'ascent_playlists_v2';
  static const _keyRecentlyPlayed = 'ascent_recently_played_v2';
  static const _keyHiddenTracks = 'ascent_hidden_tracks_v1';
  static const _keyLocalTracks = 'ascent_local_tracks_v1';
  static const _keyRecordings = 'ascent_song_recordings_v1'; // gitleaks:allow (a settings name, not a key)

  UnifiedMusicRepository({
    AudiusApiService? audius,
    DeezerItunesApiService? deezerItunes,
    LrclibLyricsService? lrclib,
    LocalAudioService? localAudio,
    YoutubeAudioService? youtube,
  }) : _audius = audius ?? AudiusApiService(),
       _deezerItunes = deezerItunes ?? DeezerItunesApiService(),
       _lrclib = lrclib ?? LrclibLyricsService(),
       _localAudio = localAudio ?? LocalAudioService(),
       _youtube = youtube ?? YoutubeAudioService();

  @override
  Future<List<MusicTrack>> getTrendingAudiusTracks() {
    return _audius.getTrendingTracks();
  }

  @override
  Future<List<MusicTrack>> searchAudiusTracks(String query) {
    return _audius.searchTracks(query);
  }

  @override
  Future<List<MusicTrack>> getDeezerChartTracks() {
    return _deezerItunes.getDeezerChartTracks();
  }

  @override
  Future<List<MusicTrack>> searchDeezerTracks(String query) {
    return _deezerItunes.searchDeezer(query);
  }

  @override
  Future<List<MusicTrack>> searchItunesTracks(String query) {
    return _deezerItunes.searchItunes(query);
  }

  /// Songs only: Deezer's catalog has real song metadata and a popularity
  /// rank, unlike YouTube search which mixes in videos of every kind. Full
  /// audio for these is found on YouTube when a song is played.
  @override
  Future<List<MusicTrack>> searchAll(String query) async {
    if (query.trim().isEmpty) return [];
    return _deezerItunes.searchDeezer(query, limit: 50);
  }

  @override
  Future<MusicTrack?> getTrackByDeezerId(int deezerId) =>
      _deezerItunes.getTrack(deezerId);

  @override
  Future<MusicTrack?> getTrackByYoutubeId(String videoId) =>
      _youtube.getVideoTrack(videoId);

  @override
  Future<void> warmUp() => _youtube.warmUp();

  @override
  void forgetStream(MusicTrack track) {
    final videoId =
        YoutubeAudioService.youtubeVideoIdOf(track) ??
        _recordings?[track.id]?.videoId;
    if (videoId != null) _youtube.forgetStream(videoId);
    // Its next lookup searches again, in case the recording was the problem
    if (_recordings?.remove(track.id) != null) _saveRecordings();
  }

  /// The YouTube recording each catalog song was matched to before
  /// (track id -> video and its length), so playing or downloading it again
  /// needs just a fresh link instead of the Deezer and YouTube Music lookups.
  Map<String, ({String videoId, Duration duration})>? _recordings;
  Future<void>? _recordingsLoad;

  Future<void> _loadRecordings() => _recordingsLoad ??= () async {
    final recordings = <String, ({String videoId, Duration duration})>{};
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = jsonDecode(prefs.getString(_keyRecordings) ?? '{}') as Map;
      for (final entry in raw.entries) {
        final value = entry.value as List;
        recordings[entry.key as String] = (
          videoId: value[0] as String,
          duration: Duration(seconds: (value[1] as num).toInt()),
        );
      }
    } catch (_) {}
    _recordings = recordings;
  }();

  void _rememberRecording(String trackId, MusicTrack resolved) {
    final videoId = resolved.extraMetadata?['resolvedVideoId'];
    final recordings = _recordings;
    if (videoId is! String || recordings == null) return;
    recordings.remove(trackId);
    recordings[trackId] = (videoId: videoId, duration: resolved.duration);
    while (recordings.length > 3000) {
      recordings.remove(recordings.keys.first);
    }
    _saveRecordings();
  }

  Future<void> _saveRecordings() async {
    final recordings = _recordings;
    if (recordings == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _keyRecordings,
      jsonEncode({
        for (final entry in recordings.entries)
          entry.key: [entry.value.videoId, entry.value.duration.inSeconds],
      }),
    );
  }

  @override
  Future<MusicTrack?> findFullStreamForTrack(MusicTrack track) async {
    try {
      final isCatalog =
          track.source == TrackSource.deezerPreview ||
          track.source == TrackSource.itunesPreview;
      if (isCatalog && YoutubeAudioService.youtubeVideoIdOf(track) == null) {
        await _loadRecordings();
        final known = _recordings?[track.id];
        if (known != null) {
          final url = await _youtube.getAudioStreamUrl(known.videoId);
          if (url != null) {
            return track.copyWith(
              streamUrl: url,
              duration: known.duration,
              extraMetadata: {
                ...?track.extraMetadata,
                'resolvedVideoId': known.videoId,
              },
            );
          }
        }
      }

      // Catalog songs: find the exact recording (not a clean edit, cover or
      // sped-up upload) via its ISRC on YouTube Music.
      final alreadyResolved =
          YoutubeAudioService.youtubeVideoIdOf(track) != null;
      if (track.source == TrackSource.deezerPreview && !alreadyResolved) {
        // Saved tracks can carry stale data (an expired preview link, or the
        // 30s preview length older versions stored), so refresh it first.
        final details = track.id.startsWith('deezer_')
            ? await _deezerItunes.getTrackDetails(track.id.substring(7))
            : null;
        if (details != null) {
          track = track.copyWith(
            duration: details.duration > Duration.zero
                ? details.duration
                : null,
            streamUrl: details.preview,
          );
        }
        final exact = await _youtube.resolveCatalogSong(
          track,
          isrc: details?.isrc,
        );
        if (exact != null) {
          _rememberRecording(track.id, exact);
          return exact;
        }
      }

      final resolved = await _youtube.resolvePlayableTrack(track);
      if (resolved != null && resolved.streamUrl.startsWith('http')) {
        if (isCatalog && !alreadyResolved) {
          _rememberRecording(track.id, resolved);
        }
        return resolved;
      }

      // A YouTube track that can't be streamed: fall back to the song's
      // Deezer preview rather than an unrelated upload.
      if (YoutubeAudioService.youtubeVideoIdOf(track) != null) {
        final matches = await _deezerItunes.searchDeezer(
          '${track.artist} ${track.title}',
          limit: 5,
        );
        final preview = matches
            .where((t) => t.streamUrl.startsWith('http'))
            .firstOrNull;
        if (preview == null) return null;
        return track.copyWith(
          streamUrl: preview.streamUrl,
          duration: preview.duration,
          source: TrackSource.deezerPreview,
          extraMetadata: const {},
        );
      }

      // Audius as a last resort for catalog previews
      final query = '${track.title} ${track.artist}'.trim();
      final audiusTracks = await _audius.searchTracks(query, limit: 5);
      for (final t in audiusTracks) {
        if (t.duration.inSeconds >= 60) {
          return track.copyWith(
            streamUrl: t.streamUrl,
            duration: t.duration,
            source: TrackSource.audiusFull,
          );
        }
      }
    } catch (e) {
      debugPrint('[UnifiedMusicRepository] Stream resolution failed: $e');
    }
    return null;
  }

  @override
  Future<List<MusicTrack>> scanLocalDirectory(String directoryPath) {
    return _localAudio.scanDirectory(directoryPath);
  }

  @override
  Future<List<MusicTrack>> pickAndScanLocalFiles() {
    return _localAudio.pickAudioFiles();
  }

  @override
  Future<MusicTrack> updateLocalMetadata(
    MusicTrack track, {
    required String title,
    required String artist,
    required String album,
    int? year,
    String? coverPath,
  }) {
    return _localAudio.saveMetadata(
      track,
      title: title,
      artist: artist,
      album: album,
      year: year,
      coverPath: coverPath,
    );
  }

  @override
  Future<LyricsDocument> fetchLyrics(MusicTrack track) async {
    final results = await Future.wait([
      _lrclib.fetchLyrics(track),
      _kugou.fetchWordSynced(track),
      _netease.fetchWordSynced(track),
    ]);
    final lineSynced = _withoutBlankLines(results[0]!);
    if (lineSynced.isEnhancedWordSynced || lineSynced.isInstrumental)
      return lineSynced;

    // LRCLIB's timing is matched to this recording's length, so use it to
    // place (and sanity-check) word timings from the word-level sources.
    final reference = lineSynced.isSynced ? lineSynced : LyricsDocument.empty;
    for (final wordSynced in [results[1], results[2]]) {
      if (wordSynced == null) continue;
      final aligned = alignWordLyrics(
        sanitizeWordLyrics(
          wordSynced,
          title: track.title,
          artist: track.artist,
        ),
        reference,
      );
      if (aligned != null) return aligned;
    }
    return lineSynced;
  }

  @override
  Future<LyricsDocument> fetchLyricsForIndex(MusicTrack track) =>
      _lrclib.fetchLyrics(track);

  /// LRCLIB marks pauses with empty lines; their timing already ends the
  /// previous line, so they don't need to be shown.
  static LyricsDocument _withoutBlankLines(LyricsDocument doc) {
    if (!doc.lines.any((l) => l.rawText.trim().isEmpty)) return doc;
    return LyricsDocument(
      lines: doc.lines.where((l) => l.rawText.trim().isNotEmpty).toList(),
      isEnhancedWordSynced: doc.isEnhancedWordSynced,
      isInstrumental: doc.isInstrumental,
      isSynced: doc.isSynced,
    );
  }

  @override
  Future<List<MusicTrack>> loadLikedTracks() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyLikedTracks);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((item) => MusicTrack.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  @override
  Future<void> saveLikedTracks(List<MusicTrack> tracks) async {
    final prefs = await SharedPreferences.getInstance();
    final jsonList = tracks.map((t) => t.toJson()).toList();
    await prefs.setString(_keyLikedTracks, jsonEncode(jsonList));
  }

  @override
  Future<List<MusicTrack>> loadLocalTracks() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyLocalTracks);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return [
        for (final item in list)
          if (item is Map) MusicTrack.fromJson(Map<String, dynamic>.from(item)),
      ];
    } catch (_) {
      return [];
    }
  }

  @override
  Future<void> saveLocalTracks(List<MusicTrack> tracks) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _keyLocalTracks,
      jsonEncode(tracks.map((t) => t.toJson()).toList()),
    );
  }

  @override
  Future<List<Playlist>> loadPlaylists() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyPlaylists);
    if (raw == null || raw.isEmpty) {
      return [];
    }
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((item) => Playlist.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  @override
  Future<void> savePlaylists(List<Playlist> playlists) async {
    final prefs = await SharedPreferences.getInstance();
    final jsonList = playlists.map((p) => p.toJson()).toList();
    await prefs.setString(_keyPlaylists, jsonEncode(jsonList));
  }

  @override
  Future<List<MusicTrack>> loadRecentlyPlayed() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyRecentlyPlayed);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((item) => MusicTrack.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  @override
  Future<void> saveRecentlyPlayed(List<MusicTrack> tracks) async {
    final prefs = await SharedPreferences.getInstance();
    final jsonList = tracks.take(30).map((t) => t.toJson()).toList();
    await prefs.setString(_keyRecentlyPlayed, jsonEncode(jsonList));
  }

  @override
  Future<List<MusicTrack>> loadHiddenTracks() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyHiddenTracks);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((item) => MusicTrack.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  @override
  Future<void> saveHiddenTracks(List<MusicTrack> tracks) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _keyHiddenTracks,
      jsonEncode(tracks.map((t) => t.toJson()).toList()),
    );
  }
}

final musicRepositoryProvider = Provider<IMusicRepository>((ref) {
  return UnifiedMusicRepository();
});
