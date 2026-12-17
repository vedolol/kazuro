import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../data/repositories/unified_music_repository.dart';
import '../domain/models/music_track.dart';
import '../domain/models/playlist.dart';
import '../domain/repositories/i_music_repository.dart';

enum ActiveView {
  home,
  search,
  tasteLab,
  liked,
  localFolders,
  playlistDetail,
  hidden,
  artist,
  album,
  following,
  downloads,
  // The Library tab: every saved collection at a glance
  library,
  // The Lyrics tab: big synced lyrics of the playing song
  lyrics,
}

@immutable
class LibraryState {
  final List<MusicTrack> trendingAudius;
  final List<MusicTrack> deezerCharts;
  final List<MusicTrack> recentlyPlayed;
  final List<MusicTrack> likedTracks;

  /// Songs the user chose to hide: left out of search and home, skipped
  /// in the queue.
  final List<MusicTrack> hiddenTracks;
  final List<Playlist> playlists;
  final List<MusicTrack> localTracks;
  final List<String> localFolderPaths;
  final bool isLoadingTrending;
  final bool isLoadingSearch;
  final String searchQuery;
  final List<MusicTrack> searchResults;
  final ActiveView activeView;
  final String? selectedPlaylistId;

  /// True once liked songs, playlists etc. have been read from disk (sync
  /// must not mistake the empty starting state for "everything deleted").
  final bool isLibraryLoaded;

  const LibraryState({
    this.trendingAudius = const [],
    this.deezerCharts = const [],
    this.recentlyPlayed = const [],
    this.likedTracks = const [],
    this.hiddenTracks = const [],
    this.playlists = const [],
    this.localTracks = const [],
    this.localFolderPaths = const [],
    this.isLoadingTrending = false,
    this.isLoadingSearch = false,
    this.searchQuery = '',
    this.searchResults = const [],
    this.activeView = ActiveView.home,
    this.selectedPlaylistId,
    this.isLibraryLoaded = false,
  });

  bool isTrackLiked(MusicTrack track) {
    return likedTracks.any((t) => t.id == track.id);
  }

  /// Matches by id and by title + artist, so the same song from another
  /// source stays hidden too.
  bool isTrackHidden(MusicTrack track) {
    final key = _songKey(track);
    return hiddenTracks.any((t) => t.id == track.id || _songKey(t) == key);
  }

  List<MusicTrack> withoutHidden(List<MusicTrack> tracks) =>
      hiddenTracks.isEmpty
      ? tracks
      : tracks.where((t) => !isTrackHidden(t)).toList();

  Playlist? get selectedPlaylist {
    if (selectedPlaylistId == null) return null;
    return playlists.where((p) => p.id == selectedPlaylistId).firstOrNull;
  }

  /// Pinned playlists first, otherwise keeping the user's order.
  List<Playlist> get sortedPlaylists => [
    ...playlists.where((p) => p.pinned),
    ...playlists.where((p) => !p.pinned),
  ];

  LibraryState copyWith({
    List<MusicTrack>? trendingAudius,
    List<MusicTrack>? deezerCharts,
    List<MusicTrack>? recentlyPlayed,
    List<MusicTrack>? likedTracks,
    List<MusicTrack>? hiddenTracks,
    List<Playlist>? playlists,
    List<MusicTrack>? localTracks,
    List<String>? localFolderPaths,
    bool? isLoadingTrending,
    bool? isLoadingSearch,
    String? searchQuery,
    List<MusicTrack>? searchResults,
    ActiveView? activeView,
    String? selectedPlaylistId,
    bool clearSelectedPlaylist = false,
    bool? isLibraryLoaded,
  }) {
    return LibraryState(
      trendingAudius: trendingAudius ?? this.trendingAudius,
      deezerCharts: deezerCharts ?? this.deezerCharts,
      recentlyPlayed: recentlyPlayed ?? this.recentlyPlayed,
      likedTracks: likedTracks ?? this.likedTracks,
      hiddenTracks: hiddenTracks ?? this.hiddenTracks,
      playlists: playlists ?? this.playlists,
      localTracks: localTracks ?? this.localTracks,
      localFolderPaths: localFolderPaths ?? this.localFolderPaths,
      isLoadingTrending: isLoadingTrending ?? this.isLoadingTrending,
      isLoadingSearch: isLoadingSearch ?? this.isLoadingSearch,
      searchQuery: searchQuery ?? this.searchQuery,
      searchResults: searchResults ?? this.searchResults,
      activeView: activeView ?? this.activeView,
      selectedPlaylistId: clearSelectedPlaylist
          ? null
          : (selectedPlaylistId ?? this.selectedPlaylistId),
      isLibraryLoaded: isLibraryLoaded ?? this.isLibraryLoaded,
    );
  }
}

class LibraryController extends StateNotifier<LibraryState> {
  final IMusicRepository _repo;
  final _uuid = const Uuid();

  LibraryController(this._repo) : super(const LibraryState()) {
    init();
  }

  Future<void> init() async {
    state = state.copyWith(isLoadingTrending: true);

    // Load persisted data in parallel
    final liked = await _repo.loadLikedTracks();
    final playlists = await _repo.loadPlaylists();
    final recent = await _repo.loadRecentlyPlayed();

    final hidden = await _repo.loadHiddenTracks();
    final local = await _repo.loadLocalTracks();
    if (!mounted) return;
    state = state.copyWith(
      likedTracks: liked,
      hiddenTracks: hidden,
      playlists: playlists,
      recentlyPlayed: recent,
      localTracks: local,
      isLibraryLoaded: true,
    );

    // Load live network feeds
    await refreshHomeFeeds();
  }

  Future<void> refreshHomeFeeds() async {
    state = state.copyWith(isLoadingTrending: true);
    try {
      final audiusFuture = _repo.getTrendingAudiusTracks();
      final deezerFuture = _repo.getDeezerChartTracks();

      final results = await Future.wait([audiusFuture, deezerFuture]);
      if (!mounted) return;
      state = state.copyWith(
        trendingAudius: results[0],
        deezerCharts: results[1],
        isLoadingTrending: false,
      );
    } catch (e) {
      debugPrint('[LibraryController] Error loading feeds: $e');
      if (mounted) state = state.copyWith(isLoadingTrending: false);
    }
  }

  // --- Search ---
  Timer? _searchDebounce;
  int _searchSeq = 0;

  /// Debounced search. Every keystroke bumps [_searchSeq], so responses for
  /// older queries that arrive late are dropped instead of overwriting newer ones.
  void performSearch(String query) {
    final trimmed = query.trim();
    final seq = ++_searchSeq;
    _searchDebounce?.cancel();

    if (trimmed.isEmpty) {
      state = state.copyWith(
        searchQuery: '',
        searchResults: [],
        isLoadingSearch: false,
      );
      return;
    }

    state = state.copyWith(searchQuery: trimmed, isLoadingSearch: true);
    _searchDebounce = Timer(
      const Duration(milliseconds: 350),
      () => _runSearch(trimmed, seq),
    );
  }

  Future<void> _runSearch(String query, int seq) async {
    List<MusicTrack> online = [];
    try {
      online = await _repo.searchAll(query);
    } catch (e) {
      debugPrint('[LibraryController] Search failed: $e');
    }
    if (seq != _searchSeq) return;

    final q = query.toLowerCase();
    final local = state.localTracks
        .where(
          (t) =>
              t.title.toLowerCase().contains(q) ||
              t.artist.toLowerCase().contains(q),
        )
        .toList();

    state = state.copyWith(
      searchResults: state.withoutHidden(
        rankSearchResults(query, [...local, ...online]),
      ),
      isLoadingSearch: false,
    );
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    super.dispose();
  }

  // --- Views ---
  void navigateTo(ActiveView view, {String? playlistId}) {
    state = state.copyWith(
      activeView: view,
      selectedPlaylistId: playlistId,
      clearSelectedPlaylist: playlistId == null,
    );
  }

  // --- Liked Tracks ---
  Future<void> toggleLikeTrack(MusicTrack track) async {
    final isLiked = state.isTrackLiked(track);
    final updated = List<MusicTrack>.from(state.likedTracks);
    if (isLiked) {
      updated.removeWhere((t) => t.id == track.id);
    } else {
      updated.insert(0, track);
    }

    state = state.copyWith(likedTracks: updated);
    await _repo.saveLikedTracks(updated);
  }

  // --- Sync ---
  /// Replaces liked songs, hidden songs and playlists with what sync
  /// produced, and saves them.
  Future<void> applySynced({
    required List<MusicTrack> liked,
    required List<MusicTrack> hidden,
    required List<Playlist> playlists,
  }) async {
    final selectedGone =
        state.selectedPlaylistId != null &&
        !playlists.any((p) => p.id == state.selectedPlaylistId);
    state = state.copyWith(
      likedTracks: liked,
      hiddenTracks: hidden,
      playlists: playlists,
      clearSelectedPlaylist: selectedGone,
      activeView: selectedGone && state.activeView == ActiveView.playlistDetail
          ? ActiveView.home
          : null,
    );
    await Future.wait([
      _repo.saveLikedTracks(liked),
      _repo.saveHiddenTracks(hidden),
      _repo.savePlaylists(playlists),
    ]);
  }

  /// Adds a playlist built elsewhere (e.g. imported from Spotify).
  Future<Playlist> addPlaylist(String name, List<MusicTrack> tracks) async {
    final playlist = Playlist(
      id: 'pl_${_uuid.v4().substring(0, 8)}',
      name: name.trim().isEmpty ? 'Imported playlist' : name.trim(),
      createdAt: DateTime.now(),
      tracks: tracks,
    );
    final updated = [...state.playlists, playlist];
    state = state.copyWith(playlists: updated);
    await _repo.savePlaylists(updated);
    return playlist;
  }

  // --- Hidden songs ---
  Future<void> toggleHideTrack(MusicTrack track) async {
    final hidden = state.isTrackHidden(track);
    final key = _songKey(track);
    final updated = hidden
        ? state.hiddenTracks
              .where((t) => t.id != track.id && _songKey(t) != key)
              .toList()
        : [track, ...state.hiddenTracks];
    state = state.copyWith(
      hiddenTracks: updated,
      searchResults: hidden
          ? null
          : state.searchResults.where((t) => _songKey(t) != key).toList(),
    );
    await _repo.saveHiddenTracks(updated);
  }

  // --- Playlists CRUD ---
  Future<Playlist> createPlaylist(
    String name, {
    String description = '',
  }) async {
    final newPlaylist = Playlist(
      id: 'pl_${_uuid.v4().substring(0, 8)}',
      name: name.trim().isEmpty ? 'Untitled Playlist' : name.trim(),
      description: description,
      createdAt: DateTime.now(),
      tracks: const [],
    );

    final updated = [...state.playlists, newPlaylist];
    state = state.copyWith(playlists: updated);
    await _repo.savePlaylists(updated);
    return newPlaylist;
  }

  Future<void> renamePlaylist(String playlistId, String newName) async {
    await updatePlaylist(playlistId, name: newName);
  }

  /// Renames a playlist and updates its description or cover.
  ///
  /// Passing a null [customCoverUrl] leaves the cover untouched; set
  /// [clearCustomCover] to remove it.
  Future<void> updatePlaylist(
    String playlistId, {
    String? name,
    String? description,
    String? customCoverUrl,
    bool clearCustomCover = false,
    bool? pinned,
  }) async {
    final updated = state.playlists.map((p) {
      if (p.id != playlistId) return p;
      final cleanName = name?.trim();
      return p.copyWith(
        name: cleanName == null || cleanName.isEmpty ? p.name : cleanName,
        description: description?.trim(),
        customCoverUrl: customCoverUrl,
        clearCustomCover: clearCustomCover,
        pinned: pinned,
      );
    }).toList();

    state = state.copyWith(playlists: updated);
    await _repo.savePlaylists(updated);
  }

  Future<void> togglePlaylistPin(String playlistId) async {
    final playlist = state.playlists
        .where((p) => p.id == playlistId)
        .firstOrNull;
    if (playlist == null) return;
    await updatePlaylist(playlistId, pinned: !playlist.pinned);
  }

  Future<void> deletePlaylist(String playlistId) async {
    final updated = state.playlists.where((p) => p.id != playlistId).toList();
    final resetActive = state.selectedPlaylistId == playlistId;

    state = state.copyWith(
      playlists: updated,
      clearSelectedPlaylist: resetActive,
      activeView: resetActive ? ActiveView.home : state.activeView,
    );
    await _repo.savePlaylists(updated);
  }

  Future<void> addTrackToPlaylist(String playlistId, MusicTrack track) async {
    final updated = state.playlists.map((p) {
      if (p.id == playlistId) {
        if (!p.tracks.any((t) => t.id == track.id)) {
          return p.copyWith(tracks: [...p.tracks, track]);
        }
      }
      return p;
    }).toList();

    state = state.copyWith(playlists: updated);
    await _repo.savePlaylists(updated);
  }

  /// Adds several songs to an existing playlist, skipping ones already in it.
  /// Returns the updated playlist, or null if it no longer exists.
  Future<Playlist?> addTracksToPlaylist(
    String playlistId,
    List<MusicTrack> tracks,
  ) async {
    Playlist? result;
    final updated = state.playlists.map((p) {
      if (p.id != playlistId) return p;
      final have = {for (final t in p.tracks) t.id};
      final fresh = [
        for (final t in tracks)
          if (have.add(t.id)) t,
      ];
      return result = p.copyWith(tracks: [...p.tracks, ...fresh]);
    }).toList();
    if (result == null) return null;
    state = state.copyWith(playlists: updated);
    await _repo.savePlaylists(updated);
    return result;
  }

  Future<void> removeTrackFromPlaylist(
    String playlistId,
    String trackId,
  ) async {
    final updated = state.playlists.map((p) {
      if (p.id == playlistId) {
        return p.copyWith(
          tracks: p.tracks.where((t) => t.id != trackId).toList(),
        );
      }
      return p;
    }).toList();

    state = state.copyWith(playlists: updated);
    await _repo.savePlaylists(updated);
  }

  // --- Local Folders & Files ---
  Future<void> importLocalFolder(String path) async {
    final scanned = await _repo.scanLocalDirectory(path);
    if (scanned.isEmpty) return;
    final updated = [...state.localTracks];
    for (final t in scanned) {
      if (!updated.any((x) => x.id == t.id)) {
        updated.add(t);
      }
    }
    state = state.copyWith(localTracks: updated);
    await _repo.saveLocalTracks(updated);
  }

  Future<void> pickAndImportLocalFiles() async {
    final newTracks = await _repo.pickAndScanLocalFiles();
    if (newTracks.isEmpty) return;

    final updated = [...state.localTracks];
    for (final t in newTracks) {
      if (!updated.any((x) => x.id == t.id)) {
        updated.add(t);
      }
    }
    state = state.copyWith(localTracks: updated);
    await _repo.saveLocalTracks(updated);
  }

  Future<void> pickAndImportDirectory() async {
    // Uses file picker dialog inside local audio service
    final repo = _repo as UnifiedMusicRepository;
    final scanned = await repo.pickAndScanLocalFiles();
    if (scanned.isEmpty) return;

    final updated = [...state.localTracks];
    for (final t in scanned) {
      if (!updated.any((x) => x.id == t.id)) {
        updated.add(t);
      }
    }
    state = state.copyWith(localTracks: updated);
    await _repo.saveLocalTracks(updated);
  }

  /// Writes edited tags into a local file and replaces the track everywhere
  /// it appears (local files, liked songs, playlists, recent history).
  Future<MusicTrack> updateLocalMetadata(
    MusicTrack track, {
    required String title,
    required String artist,
    required String album,
    int? year,
    String? coverPath,
  }) async {
    final updated = await _repo.updateLocalMetadata(
      track,
      title: title,
      artist: artist,
      album: album,
      year: year,
      coverPath: coverPath,
    );

    MusicTrack swap(MusicTrack item) => item.id == updated.id ? updated : item;
    final playlists = [
      for (final playlist in state.playlists)
        playlist.copyWith(tracks: playlist.tracks.map(swap).toList()),
    ];
    state = state.copyWith(
      localTracks: state.localTracks.map(swap).toList(),
      likedTracks: state.likedTracks.map(swap).toList(),
      hiddenTracks: state.hiddenTracks.map(swap).toList(),
      recentlyPlayed: state.recentlyPlayed.map(swap).toList(),
      playlists: playlists,
    );
    await Future.wait([
      _repo.saveLikedTracks(state.likedTracks),
      _repo.saveHiddenTracks(state.hiddenTracks),
      _repo.saveRecentlyPlayed(state.recentlyPlayed),
      _repo.savePlaylists(playlists),
      _repo.saveLocalTracks(state.localTracks),
    ]);
    return updated;
  }

  /// Recently played songs from another device (sync).
  Future<void> applySyncedRecent(List<MusicTrack> recent) async {
    final trimmed = recent.take(30).toList();
    state = state.copyWith(recentlyPlayed: trimmed);
    await _repo.saveRecentlyPlayed(trimmed);
  }

  Future<void> addRecentlyPlayed(MusicTrack track) async {
    final updated = List<MusicTrack>.from(state.recentlyPlayed);
    updated.removeWhere((t) => t.id == track.id);
    updated.insert(0, track);
    final trimmed = updated.take(30).toList();
    state = state.copyWith(recentlyPlayed: trimmed);
    await _repo.saveRecentlyPlayed(trimmed);
  }
}

final libraryControllerProvider =
    StateNotifierProvider<LibraryController, LibraryState>((ref) {
      final repo = ref.read(musicRepositoryProvider);
      return LibraryController(repo);
    });

String _songKey(MusicTrack t) =>
    '${_normalize(t.title)}|${_normalize(t.artist)}';

String _normalize(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'\(.*?\)|\[.*?\]'), ' ')
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
    .trim();

const _fillerWords = {
  'the',
  'a',
  'an',
  'of',
  'and',
  'feat',
  'ft',
  'by',
  'with',
  'to',
  'in',
  'on',
};

/// Keeps only songs whose title + artist contain every meaningful word of
/// [query] (the last word may be partially typed), removes duplicates, and
/// orders the rest local files first, then uncensored before censored
/// ("edited") releases, then by popularity.
@visibleForTesting
List<MusicTrack> rankSearchResults(String query, List<MusicTrack> tracks) {
  final allWords = _normalize(query)
      .split(' ')
      .where((w) => w.isNotEmpty)
      .toList();
  if (allWords.isEmpty) return tracks;
  final meaningful = allWords.where((w) => !_fillerWords.contains(w)).toList();
  final qWords = meaningful.isEmpty ? allWords : meaningful;
  final lastWord = allWords.last;

  bool matches(MusicTrack t) {
    final words = '${_normalize(t.title)} ${_normalize(t.artist)}'
        .split(' ')
        .toSet();
    return qWords.every(
      (w) =>
          words.contains(w) ||
          (w == lastWord && words.any((x) => x.startsWith(w))),
    );
  }

  int popularity(MusicTrack t) {
    final rank = t.extraMetadata?['deezerRank'];
    return rank is num ? rank.toInt() : 0;
  }

  final indexed = [
    for (var i = 0; i < tracks.length; i++)
      if (matches(tracks[i])) (tracks[i], i),
  ];
  indexed.sort((a, b) {
    final aLocal = a.$1.source == TrackSource.localFile ? 1 : 0;
    final bLocal = b.$1.source == TrackSource.localFile ? 1 : 0;
    if (aLocal != bLocal) return bLocal - aLocal;
    // Censored "edited" releases go after the originals, so the original wins
    // the duplicate check below
    final aEdited = a.$1.extraMetadata?['explicitContent'] == 3 ? 1 : 0;
    final bEdited = b.$1.extraMetadata?['explicitContent'] == 3 ? 1 : 0;
    if (aEdited != bEdited) return aEdited - bEdited;
    final byPopularity = popularity(b.$1).compareTo(popularity(a.$1));
    return byPopularity != 0 ? byPopularity : a.$2.compareTo(b.$2);
  });

  final seen = <String>{};
  return [
    for (final (t, _) in indexed)
      if (seen.add('${_normalize(t.title)}|${_normalize(t.artist)}')) t,
  ];
}
