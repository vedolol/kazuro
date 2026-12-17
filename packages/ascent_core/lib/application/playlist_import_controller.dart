import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/datasources/playlist_import_service.dart';
import '../domain/models/music_track.dart';
import '../domain/models/playlist.dart';
import 'library_controller.dart';

enum ImportStage { idle, reading, matching, done, failed }

@immutable
class ImportState {
  final ImportStage stage;
  final String? name;
  final int matched;
  final int processed;
  final int total;

  /// Songs the source playlist has beyond what could be read (Spotify
  /// without login: first 100).
  final int notRead;
  final List<String> missing;
  final Playlist? playlist;
  final String? error;

  const ImportState({
    this.stage = ImportStage.idle,
    this.name,
    this.matched = 0,
    this.processed = 0,
    this.total = 0,
    this.notRead = 0,
    this.missing = const [],
    this.playlist,
    this.error,
  });

  bool get isRunning =>
      stage == ImportStage.reading || stage == ImportStage.matching;
}

/// Imports a Spotify / YouTube playlist into a new playlist, or into an
/// existing one.
class PlaylistImportController extends StateNotifier<ImportState> {
  final Ref _ref;
  final PlaylistImportService _service;

  PlaylistImportController(this._ref, {PlaylistImportService? service})
    : _service = service ?? PlaylistImportService(),
      super(const ImportState());

  void reset() {
    if (!state.isRunning) state = const ImportState();
  }

  Future<void> import(String text, {String? intoPlaylistId}) async {
    if (state.isRunning) return;
    final link = parsePlaylistLink(text);
    if (link == null) {
      state = const ImportState(
        stage: ImportStage.failed,
        error: 'Paste a link to a Spotify playlist or album, or a YouTube / YouTube Music playlist.',
      );
      return;
    }

    state = const ImportState(stage: ImportStage.reading);
    final ({String name, List<ImportItem> items, int total}) source;
    try {
      source = await _service.fetch(link);
    } on FormatException catch (e) {
      state = ImportState(stage: ImportStage.failed, error: e.message);
      return;
    } catch (e) {
      debugPrint('[Import] Reading failed: $e');
      state = const ImportState(
        stage: ImportStage.failed,
        error:
            "Couldn't open that playlist. Check the link and your connection.",
      );
      return;
    }
    if (source.items.isEmpty) {
      state = ImportState(
        stage: ImportStage.failed,
        name: source.name,
        error: 'That playlist is empty.',
      );
      return;
    }

    final items = source.items;
    final results = List<MusicTrack?>.filled(items.length, null);
    var processed = 0;
    state = ImportState(
      stage: ImportStage.matching,
      name: source.name,
      total: items.length,
    );

    // A few at a time: quick, without hitting the catalog's rate limit
    var next = 0;
    Future<void> worker() async {
      while (next < items.length) {
        final i = next++;
        try {
          results[i] = await _service.match(items[i]);
        } catch (e) {
          debugPrint('[Import] Matching "${items[i].title}" failed: $e');
        }
        processed++;
        if (mounted) {
          state = ImportState(
            stage: ImportStage.matching,
            name: source.name,
            total: items.length,
            processed: processed,
            matched: results.whereType<MusicTrack>().length,
          );
        }
      }
    }

    await Future.wait(List.generate(5, (_) => worker()));

    // Keep the original order, without duplicates
    final seen = <String>{};
    final tracks = [
      for (final t in results)
        if (t != null && seen.add(t.id)) t,
    ];
    final missing = [
      for (var i = 0; i < items.length; i++)
        if (results[i] == null) '${items[i].artist} – ${items[i].title}',
    ];
    final library = _ref.read(libraryControllerProvider.notifier);
    Playlist? playlist;
    if (tracks.isNotEmpty) {
      if (intoPlaylistId != null) {
        playlist = await library.addTracksToPlaylist(intoPlaylistId, tracks);
      }
      playlist ??= await library.addPlaylist(source.name, tracks);
    }

    state = ImportState(
      stage: tracks.isEmpty ? ImportStage.failed : ImportStage.done,
      name: source.name,
      total: items.length,
      processed: items.length,
      matched: tracks.length,
      notRead: source.total - items.length,
      missing: missing,
      playlist: playlist,
      error: tracks.isEmpty ? "None of the songs could be found." : null,
    );
  }
}

final playlistImportProvider =
    StateNotifierProvider<PlaylistImportController, ImportState>(
      (ref) => PlaylistImportController(ref),
    );
