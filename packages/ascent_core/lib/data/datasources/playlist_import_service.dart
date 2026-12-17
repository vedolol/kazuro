import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../domain/models/music_track.dart';
import 'deezer_itunes_api_service.dart';
import 'yt_dlp_service.dart';

enum PlaylistSourceKind { spotify, youtube }

/// A playlist link the importer understands.
@immutable
class PlaylistLink {
  final PlaylistSourceKind kind;

  /// Spotify: `playlist/ID` or `album/ID`. YouTube: the full URL.
  final String ref;

  const PlaylistLink(this.kind, this.ref);
}

/// One song from the source playlist, before matching.
@immutable
class ImportItem {
  final String title;
  final String artist;
  final Duration duration;
  final bool? explicit;
  final String? youtubeId;

  const ImportItem({
    required this.title,
    required this.artist,
    required this.duration,
    this.explicit,
    this.youtubeId,
  });
}

final _spotify = RegExp(
  r'(?:open\.spotify\.com/(?:intl-[a-z]+/)?|spotify:)(playlist|album)[/:]([A-Za-z0-9]{22})',
);
final _youtubeList = RegExp(r'[?&]list=([A-Za-z0-9_-]+)');

PlaylistLink? parsePlaylistLink(String text) {
  final t = text.trim();
  final sp = _spotify.firstMatch(t);
  if (sp != null)
    return PlaylistLink(
      PlaylistSourceKind.spotify,
      '${sp.group(1)}/${sp.group(2)}',
    );
  if ((t.contains('youtube.com') || t.contains('youtu.be')) &&
      _youtubeList.hasMatch(t)) {
    final list = _youtubeList.firstMatch(t)!.group(1)!;
    final host = t.contains('music.youtube.com')
        ? 'music.youtube.com'
        : 'www.youtube.com';
    return PlaylistLink(
      PlaylistSourceKind.youtube,
      'https://$host/playlist?list=$list',
    );
  }
  return null;
}

String _norm(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'\s*[\(\[].*?[\)\]]'), '')
    .replaceAll(RegExp(r'\s+-\s+.*$'), '') // " - Remastered 2011" etc.
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
    .trim();

Set<String> _artistNames(String s) => s
    .toLowerCase()
    .split(RegExp(r',|&|\bfeat\.?\b|\bft\.?\b|\bx\b|\band\b|/'))
    .map(
      (a) => a.replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ').trim(),
    )
    .where((a) => a.isNotEmpty)
    .toSet();

/// "Artist - Title (Official Video)" style video titles -> (artist, title).
@visibleForTesting
({String artist, String title}) splitVideoTitle(
  String videoTitle,
  String uploader,
) {
  var title = videoTitle
      .replaceAll(
        RegExp(
          r'\s*[\(\[][^\)\]]*(official|video|audio|lyric|visualizer|4k|hd|mv)[^\)\]]*[\)\]]',
          caseSensitive: false,
        ),
        '',
      )
      .trim();
  var artist = uploader
      .replaceAll(RegExp(r'\s*-\s*Topic$', caseSensitive: false), '')
      .replaceAll(RegExp(r'VEVO$'), '')
      .trim();
  final dash = title.indexOf(' - ');
  if (dash > 0 && !uploader.endsWith(' - Topic')) {
    artist = title.substring(0, dash).trim();
    title = title.substring(dash + 3).trim();
  }
  return (artist: artist, title: title);
}

/// Reads Spotify / YouTube playlists and matches their songs to the catalog.
class PlaylistImportService {
  final Dio _dio;
  final DeezerItunesApiService _deezer;
  final YtDlpService _ytDlp;

  PlaylistImportService({
    Dio? dio,
    DeezerItunesApiService? deezer,
    YtDlpService? ytDlp,
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 10),
               receiveTimeout: const Duration(seconds: 20),
               headers: {
                 'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/130 Safari/537.36',
               },
               responseType: ResponseType.plain,
             ),
           ),
       _deezer = deezer ?? DeezerItunesApiService(),
       _ytDlp = ytDlp ?? YtDlpService();

  /// The playlist's name, its songs and (Spotify) how many it has in total,
  /// since only the first 100 can be read without a Spotify login.
  Future<({String name, List<ImportItem> items, int total})> fetch(
    PlaylistLink link,
  ) async {
    switch (link.kind) {
      case PlaylistSourceKind.spotify:
        final html =
            (await _dio.get<String>(
              'https://open.spotify.com/embed/${link.ref}',
            )).data ??
            '';
        final data = RegExp(
          r'<script id="__NEXT_DATA__" type="application/json">(.*?)</script>',
          dotAll: true,
        ).firstMatch(html);
        if (data == null)
          throw const FormatException(
            "Couldn't read that Spotify playlist. Is it public?",
          );
        final entity =
            (jsonDecode(data.group(1)!)
                    as Map)['props']['pageProps']['state']['data']['entity']
                as Map;
        final items = [
          for (final t in (entity['trackList'] as List? ?? []).cast<Map>())
            ImportItem(
              title: t['title'] as String? ?? '',
              artist: (t['subtitle'] as String? ?? '').replaceAll(' ', ' '),
              duration: Duration(
                milliseconds: (t['duration'] as num?)?.toInt() ?? 0,
              ),
              explicit: t['isExplicit'] as bool?,
            ),
        ];
        var total = items.length;
        if (link.ref.startsWith('playlist/') && items.length >= 100) {
          // The regular page states the real size
          try {
            // (Only served to simple clients; browsers get a page without it)
            final page =
                (await _dio.get<String>(
                  'https://open.spotify.com/${link.ref}',
                  options: Options(headers: {'User-Agent': 'Mozilla/5.0'}),
                )).data ??
                '';
            final count = RegExp(r'music:song_count" content="(\d+)"')
                .firstMatch(page);
            if (count != null) total = int.parse(count.group(1)!);
          } catch (_) {}
        }
        return (
          name: (entity['name'] as String?) ?? 'Spotify playlist',
          items: items,
          total: total,
        );

      case PlaylistSourceKind.youtube:
        final result = await _ytDlp.playlistEntries(link.ref);
        if (result == null || result.entries.isEmpty) {
          throw const FormatException(
            "Couldn't read that YouTube playlist. Is it public?",
          );
        }
        final items = [
          for (final e in result.entries)
            if (e.title.isNotEmpty &&
                e.title != '[Private video]' &&
                e.title != '[Deleted video]')
              () {
                final split = splitVideoTitle(e.title, e.uploader);
                return ImportItem(
                  title: split.title,
                  artist: split.artist,
                  duration: e.duration,
                  youtubeId: e.id,
                );
              }(),
        ];
        return (
          name: result.name.isEmpty ? 'YouTube playlist' : result.name,
          items: items,
          total: items.length,
        );
    }
  }

  static final _variantWords = RegExp(
    r'\b(remix|live|acoustic|instrumental|karaoke|sped ?up|slowed|reverb|8d|cover|in the style of|emulation|version|edit|mix)\b',
    caseSensitive: false,
  );
  static final _featureWords = RegExp(
    r'\b(with|feat|ft)\b',
    caseSensitive: false,
  );

  /// The catalog song for [item], or a YouTube-only track for YouTube songs
  /// the catalog doesn't have, or null.
  Future<MusicTrack?> match(ImportItem item) async {
    final title = _norm(item.title);
    final artists = _artistNames(item.artist);
    if (title.isEmpty) return null;
    final firstArtist = item.artist
        .split(RegExp(r',|&| feat\.? | ft\.? ', caseSensitive: false))
        .first
        .trim();
    // Music videos run longer than the song (intros, outros)
    final tolerance = item.youtubeId != null
        ? const Duration(seconds: 30)
        : const Duration(seconds: 7);

    MusicTrack? best;
    var bestScore = -1 << 30;
    final queries = {
      '$firstArtist $title',
      '${item.artist} ${item.title}',
      'artist:"$firstArtist" track:"$title"',
    };
    for (final query in queries) {
      final results = await _deezer.searchDeezer(query, limit: 15);
      for (final t in results) {
        final candidateTitle = _norm(t.title);
        final exactTitle = candidateTitle == title;
        if (!exactTitle &&
            !candidateTitle.startsWith(title) &&
            !title.startsWith(candidateTitle))
          continue;
        final candidateArtists = _artistNames(t.artist);
        if (artists.isNotEmpty &&
            candidateArtists.intersection(artists).isEmpty)
          continue;
        final diff = (t.duration - item.duration).abs();
        if (item.duration > Duration.zero && diff > tolerance) continue;
        if (item.youtubeId != null &&
            diff > const Duration(seconds: 7) &&
            !exactTitle)
          continue;

        var score = 100 - diff.inSeconds;
        if (exactTitle) score += 20;
        // Versions the original isn't: "(with JENNIE)", remixes, karaoke...
        if (_variantWords.hasMatch(t.title) &&
            !_variantWords.hasMatch(item.title))
          score -= 60;
        if (_featureWords.hasMatch(t.title) &&
            !_featureWords.hasMatch(item.title) &&
            artists.length < 2)
          score -= 25;
        if (t.extraMetadata?['explicitContent'] == 3)
          score -= 30; // censored release
        final explicit = t.extraMetadata?['explicitLyrics'] == true;
        if (item.explicit != null && item.explicit == explicit) score += 10;
        if (score > bestScore) {
          best = t;
          bestScore = score;
        }
      }
      if (best != null && bestScore >= 80) break;
    }
    if (best != null) return best;

    final id = item.youtubeId;
    if (id == null) return null;
    return MusicTrack(
      id: 'yt_$id',
      title: item.title,
      artist: item.artist,
      album: '',
      artUrl: 'https://i.ytimg.com/vi/$id/hqdefault.jpg',
      streamUrl: id,
      duration: item.duration,
      source: TrackSource.streamFull,
      extraMetadata: {'videoId': id},
    );
  }
}
