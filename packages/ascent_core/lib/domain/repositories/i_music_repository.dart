import '../models/music_track.dart';
import '../models/lyric_models.dart';
import '../models/playlist.dart';

abstract class IMusicRepository {
  Future<List<MusicTrack>> getTrendingAudiusTracks();
  Future<List<MusicTrack>> searchAudiusTracks(String query);
  Future<List<MusicTrack>> getDeezerChartTracks();
  Future<List<MusicTrack>> searchDeezerTracks(String query);
  Future<List<MusicTrack>> searchItunesTracks(String query);
  Future<List<MusicTrack>> searchAll(String query);
  Future<MusicTrack?> findFullStreamForTrack(MusicTrack previewTrack);
  Future<MusicTrack?> getTrackByDeezerId(int deezerId);
  Future<MusicTrack?> getTrackByYoutubeId(String videoId);

  /// Gets stream lookups ready ahead of the first song (starts yt-dlp).
  Future<void> warmUp();

  /// Forgets any remembered stream link for [track] (after the player
  /// couldn't open it), so the next lookup gets a fresh one.
  void forgetStream(MusicTrack track);

  Future<List<MusicTrack>> scanLocalDirectory(String directoryPath);
  Future<List<MusicTrack>> pickAndScanLocalFiles();
  Future<List<MusicTrack>> loadLocalTracks();
  Future<void> saveLocalTracks(List<MusicTrack> tracks);

  /// Writes edited tags (and an optional cover) back into a local audio file.
  Future<MusicTrack> updateLocalMetadata(
    MusicTrack track, {
    required String title,
    required String artist,
    required String album,
    int? year,
    String? coverPath,
  });

  Future<LyricsDocument> fetchLyrics(MusicTrack track);

  /// Lyrics for the local search index. This only uses the fast LRCLIB
  /// source, so indexing a large library doesn't hammer every provider.
  Future<LyricsDocument> fetchLyricsForIndex(MusicTrack track);

  // Persistence
  Future<List<MusicTrack>> loadLikedTracks();
  Future<void> saveLikedTracks(List<MusicTrack> tracks);

  Future<List<Playlist>> loadPlaylists();
  Future<void> savePlaylists(List<Playlist> playlists);

  Future<List<MusicTrack>> loadRecentlyPlayed();
  Future<void> saveRecentlyPlayed(List<MusicTrack> tracks);

  Future<List<MusicTrack>> loadHiddenTracks();
  Future<void> saveHiddenTracks(List<MusicTrack> tracks);
}
