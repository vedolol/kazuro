import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/datasources/lyrics_com_service.dart';
import '../data/repositories/unified_music_repository.dart';
import '../domain/models/lyric_models.dart';
import '../domain/models/music_track.dart';
import '../domain/repositories/i_music_repository.dart';

typedef WebTrackResolver = Future<MusicTrack?> Function(WebLyricResult result);

/// One song whose lyrics contain (or nearly contain) the search text.
@immutable
class LyricsMatch {
  final MusicTrack track;
  final String line;
  final double score;

  /// True for a result found online, not in the on-device lyric index.
  final bool isWeb;

  const LyricsMatch({
    required this.track,
    required this.line,
    required this.score,
    this.isWeb = false,
  });
}

@immutable
class LyricsSearchState {
  final bool loaded;
  final bool indexing;
  final int indexed;
  final int total;
  final String query;
  final List<LyricsMatch> matches;

  /// A web lyric search is running for the current query.
  final bool webSearching;
  final String? error;

  const LyricsSearchState({
    this.loaded = false,
    this.indexing = false,
    this.indexed = 0,
    this.total = 0,
    this.query = '',
    this.matches = const [],
    this.webSearching = false,
    this.error,
  });

  LyricsSearchState copyWith({
    bool? loaded,
    bool? indexing,
    int? indexed,
    int? total,
    String? query,
    List<LyricsMatch>? matches,
    bool? webSearching,
    String? error,
  }) {
    return LyricsSearchState(
      loaded: loaded ?? this.loaded,
      indexing: indexing ?? this.indexing,
      indexed: indexed ?? this.indexed,
      total: total ?? this.total,
      query: query ?? this.query,
      matches: matches ?? this.matches,
      webSearching: webSearching ?? this.webSearching,
      error: error,
    );
  }
}

class _LyricsEntry {
  final MusicTrack track;
  final List<String> lines;
  final List<String> normalizedLines;
  final List<List<String>> lineWords;
  final String normalizedText;
  final List<String> allWords;

  _LyricsEntry(this.track, this.lines)
    : normalizedLines = [for (final line in lines) normalizeLyrics(line)],
      lineWords = [
        for (final line in lines)
          normalizeLyrics(line)
              .split(' ')
              .where((word) => word.isNotEmpty)
              .toList(),
      ],
      normalizedText = normalizeLyrics(lines.join(' ')),
      allWords = normalizeLyrics(lines.join(' '))
          .split(' ')
          .where((word) => word.isNotEmpty)
          .toList();

  Map<String, Object?> toJson() => {'track': track.toJson(), 'lines': lines};

  static _LyricsEntry? fromJson(Object? value) {
    if (value is! Map) return null;
    final rawTrack = value['track'];
    final rawLines = value['lines'];
    if (rawTrack is! Map || rawLines is! List) return null;
    try {
      final lines = [
        for (final line in rawLines)
          if (line is String && line.trim().isNotEmpty) line.trim(),
      ];
      if (lines.isEmpty) return null;
      return _LyricsEntry(
        MusicTrack.fromJson(Map<String, dynamic>.from(rawTrack)),
        lines,
      );
    } catch (_) {
      return null;
    }
  }
}

/// Lowercase, fold common accents and strip punctuation, so typing
/// "DONT STOP" finds "Don't stop" and "dont stop".
String normalizeLyrics(String value) {
  final folded = StringBuffer();
  for (final rune in value.runes) {
    final char = String.fromCharCode(rune);
    folded.write(_foldedLatin[char] ?? char);
  }
  return folded
      .toString()
      .toLowerCase()
      .replaceAll(RegExp(r"['`´‘’‚‛“”„‟]"), '')
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

const _foldedLatin = <String, String>{
  'á': 'a',
  'à': 'a',
  'â': 'a',
  'ä': 'a',
  'ã': 'a',
  'å': 'a',
  'ā': 'a',
  'ç': 'c',
  'č': 'c',
  'ć': 'c',
  'ď': 'd',
  'é': 'e',
  'è': 'e',
  'ê': 'e',
  'ë': 'e',
  'ē': 'e',
  'ě': 'e',
  'í': 'i',
  'ì': 'i',
  'î': 'i',
  'ï': 'i',
  'ī': 'i',
  'ı': 'i',
  'ñ': 'n',
  'ň': 'n',
  'ń': 'n',
  'ó': 'o',
  'ò': 'o',
  'ô': 'o',
  'ö': 'o',
  'õ': 'o',
  'ø': 'o',
  'ō': 'o',
  'ř': 'r',
  'ŕ': 'r',
  'š': 's',
  'ś': 's',
  'ş': 's',
  'ť': 't',
  'ţ': 't',
  'ú': 'u',
  'ù': 'u',
  'û': 'u',
  'ü': 'u',
  'ū': 'u',
  'ů': 'u',
  'ý': 'y',
  'ÿ': 'y',
  'ž': 'z',
  'ź': 'z',
  'ż': 'z',
  'ß': 'ss',
  'æ': 'ae',
  'œ': 'oe',
  'þ': 'th',
  'ð': 'd',
  'а': 'a',
  'б': 'b',
  'в': 'v',
  'г': 'g',
  'д': 'd',
  'е': 'e',
  'ё': 'e',
  'ж': 'zh',
  'з': 'z',
  'и': 'i',
  'й': 'y',
  'к': 'k',
  'л': 'l',
  'м': 'm',
  'н': 'n',
  'о': 'o',
  'п': 'p',
  'р': 'r',
  'с': 's',
  'т': 't',
  'у': 'u',
  'ф': 'f',
  'х': 'h',
  'ц': 'ts',
  'ч': 'ch',
  'ш': 'sh',
  'щ': 'sch',
  'ъ': '',
  'ы': 'y',
  'ь': '',
  'э': 'e',
  'ю': 'yu',
  'я': 'ya',
  'і': 'i',
  'ї': 'yi',
  'є': 'ye',
  'ґ': 'g',
};

class LyricsSearchController extends StateNotifier<LyricsSearchState> {
  LyricsSearchController(this._ref, this._webSearch, this._webTrackResolver)
    : super(const LyricsSearchState()) {
    _load();
  }

  final Ref _ref;
  final LyricsWebSearch _webSearch;
  final WebTrackResolver? _webTrackResolver;
  IMusicRepository get _repo => _ref.read(musicRepositoryProvider);

  static const _maxTracks = 2000;
  static const _fileVersion = 1;

  final Map<String, _LyricsEntry> _entries = {};
  bool _loaded = false;
  bool _loading = false;
  bool _indexing = false;
  int _indexRequest = 0;
  String _normalizedQuery = '';
  String _rawQuery = '';
  Timer? _saveTimer;
  Timer? _webDebounce;
  int _webRequest = 0;
  List<LyricsMatch> _webMatches = const [];
  final Map<String, MusicTrack?> _webTrackCache = {};

  Future<File?> _indexFile() async {
    try {
      final dir = await getApplicationSupportDirectory();
      return File(p.join(dir.path, 'lyrics_search.json'));
    } catch (_) {
      return null;
    }
  }

  Future<void> _load() async {
    if (_loaded || _loading) return;
    _loading = true;
    try {
      final file = await _indexFile();
      if (file != null && await file.exists()) {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map && decoded['version'] == _fileVersion) {
          final entries = decoded['entries'];
          if (entries is Map) {
            for (final value in entries.values) {
              final entry = _LyricsEntry.fromJson(value);
              if (entry != null) _entries[entry.track.id] = entry;
            }
          }
        }
      }
    } catch (error) {
      debugPrint('[LyricsSearch] Could not read index: $error');
    }
    _loaded = true;
    _loading = false;
    state = state.copyWith(loaded: true, indexed: _entries.length);
    _recompute();
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), () => _save());
  }

  Future<void> _save() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    try {
      final file = await _indexFile();
      if (file == null) return;
      await file.parent.create(recursive: true);
      await file.writeAsString(
        jsonEncode({
          'version': _fileVersion,
          'entries': {
            for (final entry in _entries.entries)
              entry.key: entry.value.toJson(),
          },
        }),
      );
    } catch (error) {
      debugPrint('[LyricsSearch] Could not save index: $error');
    }
  }

  /// Called by the lyrics controller whenever a song's lyrics were loaded,
  /// even if it was only opened once.
  void indexTrackLyrics(MusicTrack track, LyricsDocument document) {
    final lines = [
      for (final line in document.lines)
        if (line.rawText.trim().isNotEmpty) line.rawText.trim(),
    ];
    if (lines.isEmpty) return;
    final entry = _LyricsEntry(track, lines);
    final old = _entries[track.id];
    if (old != null &&
        old.normalizedLines.join('\n') == entry.normalizedLines.join('\n')) {
      return;
    }
    _entries[track.id] = entry;
    _scheduleSave();
    _recompute();
  }

  /// Keeps the song metadata in the index current after an edit.
  void refreshTrack(MusicTrack track) {
    final entry = _entries[track.id];
    if (entry == null) return;
    _entries[track.id] = _LyricsEntry(track, entry.lines);
    _scheduleSave();
    _recompute();
  }

  /// Searches the local lyrics index and, when needed, learns the lyrics of
  /// songs in [library] in the background.
  Future<void> search(
    String query, {
    List<MusicTrack> library = const [],
  }) async {
    await _load();
    _rawQuery = query;
    _normalizedQuery = normalizeLyrics(query);
    _webDebounce?.cancel();
    final webRequest = ++_webRequest;
    _webMatches = const [];
    // Start learning as soon as the Lyrics tab opens, not only once the user
    // has typed something, so the index is ready by the time they search.
    if (library.isNotEmpty) unawaited(indexLibrary(library));
    if (_normalizedQuery.isEmpty) {
      state = state.copyWith(
        query: query,
        matches: const [],
        webSearching: false,
        error: null,
      );
      return;
    }
    state = state.copyWith(webSearching: false);
    _recompute();
    // Local results appear immediately; the web search fills in the songs
    // whose lyrics were never downloaded to this device.
    if (_normalizedQuery.length >= 3) {
      state = state.copyWith(webSearching: true);
      _webDebounce = Timer(const Duration(milliseconds: 650), () {
        unawaited(_searchWeb(webRequest, _normalizedQuery));
      });
    }
  }

  void _recompute() {
    if (_normalizedQuery.isEmpty) return;
    state = state.copyWith(
      query: _rawQuery,
      matches: [..._findMatches(_normalizedQuery), ..._webMatches],
    );
  }

  Future<void> _searchWeb(int request, String query) async {
    if (!mounted || request != _webRequest || _normalizedQuery != query) {
      return;
    }
    state = state.copyWith(webSearching: true);
    try {
      final results = await _webSearch
          .search(query)
          .timeout(const Duration(seconds: 15));
      if (!mounted || request != _webRequest || _normalizedQuery != query) {
        return;
      }
      final local = _findMatches(query);
      final seen = <String>{
        for (final match in local)
          _songKey(match.track.title, match.track.artist),
      };
      final resolved = await Future.wait([
        for (final result in results.take(8))
          () async {
            final key = _songKey(result.title, result.artist);
            if (!seen.add(key)) return null;
            final track =
                await (_webTrackResolver ?? _resolveWebTrackFromCatalog)(
                  result,
                );
            if (track == null || !seen.add(track.id)) return null;
            return LyricsMatch(
              track: track,
              line: result.excerpt,
              score: 0,
              isWeb: true,
            );
          }(),
      ]).timeout(const Duration(seconds: 18));
      if (!mounted || request != _webRequest || _normalizedQuery != query) {
        return;
      }
      final web = [
        for (final match in resolved)
          if (match != null) match,
      ];
      _webMatches = web;
      state = state.copyWith(matches: [...local, ...web], webSearching: false);
    } catch (error) {
      debugPrint('[LyricsSearch] Web search failed: $error');
      if (mounted && request == _webRequest) {
        state = state.copyWith(webSearching: false);
      }
    }
  }

  Future<MusicTrack?> _resolveWebTrackFromCatalog(WebLyricResult result) async {
    final key = _songKey(result.title, result.artist);
    if (_webTrackCache.containsKey(key)) return _webTrackCache[key];
    try {
      final tracks = await _repo.searchAll('${result.artist} ${result.title}');
      MusicTrack? best;
      var bestScore = 0;
      final wantedTitle = normalizeLyrics(result.title);
      final wantedArtist = normalizeLyrics(result.artist);
      for (final track in tracks) {
        final title = normalizeLyrics(track.title);
        final artist = normalizeLyrics(track.artist);
        var score = 0;
        if (title == wantedTitle) {
          score += 6;
        } else if (title.contains(wantedTitle) || wantedTitle.contains(title)) {
          score += 3;
        }
        if (artist == wantedArtist) {
          score += 5;
        } else if (artist.contains(wantedArtist) ||
            wantedArtist.contains(artist)) {
          score += 2;
        }
        if (track.artUrl != null) score++;
        if (track.duration.inSeconds >= 60) score++;
        if (score > bestScore) {
          bestScore = score;
          best = track;
        }
      }
      final found = bestScore >= 4 ? best : null;
      _webTrackCache[key] = found;
      if (_webTrackCache.length > 200) {
        _webTrackCache.remove(_webTrackCache.keys.first);
      }
      return found;
    } catch (error) {
      debugPrint('[LyricsSearch] Could not resolve $key: $error');
      _webTrackCache[key] = null;
      return null;
    }
  }

  static String _songKey(String title, String artist) =>
      '${normalizeLyrics(title)}|${normalizeLyrics(artist)}';

  /// Fetches and indexes the lyrics of the user's library. Existing entries
  /// are reused, so this only downloads songs it has not seen before.
  Future<void> indexLibrary(List<MusicTrack> library) async {
    await _load();
    if (_indexing || !_loaded) return;

    final unique = <String, MusicTrack>{};
    for (final track in library) {
      if (unique.length >= _maxTracks) break;
      if (track.title.trim().isEmpty) continue;
      unique.putIfAbsent(track.id, () => track);
    }
    final tracks = unique.values.toList();
    if (tracks.isEmpty) return;

    final missing = tracks
        .where((track) => !_entries.containsKey(track.id))
        .toList();
    state = state.copyWith(
      total: tracks.length,
      indexed: tracks.where((track) => _entries.containsKey(track.id)).length,
    );
    if (missing.isEmpty) return;

    _indexing = true;
    final request = ++_indexRequest;
    state = state.copyWith(indexing: true);

    final queue = List<MusicTrack>.from(missing);
    Future<void> worker() async {
      while (request == _indexRequest && queue.isNotEmpty) {
        final track = queue.removeAt(0);
        try {
          final document = await _repo.fetchLyricsForIndex(track);
          if (request != _indexRequest) return;
          final lines = [
            for (final line in document.lines)
              if (line.rawText.trim().isNotEmpty) line.rawText.trim(),
          ];
          _entries[track.id] = _LyricsEntry(track, lines);
          _scheduleSave();
        } catch (error) {
          debugPrint('[LyricsSearch] Could not index ${track.title}: $error');
        }
        if (request != _indexRequest) return;
        state = state.copyWith(
          indexed: tracks
              .where((track) => _entries.containsKey(track.id))
              .length,
          total: tracks.length,
        );
        if (_normalizedQuery.isNotEmpty) _recompute();
      }
    }

    try {
      await Future.wait([for (var i = 0; i < 3; i++) worker()]);
    } finally {
      if (request == _indexRequest) {
        _indexing = false;
        state = state.copyWith(indexing: false, indexed: _entries.length);
        await _save();
      }
    }
  }

  void cancelIndexing() {
    _indexRequest++;
    _indexing = false;
    state = state.copyWith(indexing: false);
  }

  List<LyricsMatch> _findMatches(String query) {
    final queryWords = query.split(' ').where((w) => w.isNotEmpty).toList();
    // One or two letters match almost everything; require a real word.
    if (queryWords.isEmpty || query.length < 3) return const [];

    final matches = <LyricsMatch>[];
    for (final entry in _entries.values) {
      if (entry.lines.isEmpty) continue;
      final best = _bestLine(entry, query, queryWords);
      if (best == null) continue;
      matches.add(
        LyricsMatch(track: entry.track, line: best.line, score: best.score),
      );
    }
    matches.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      return a.track.title.toLowerCase().compareTo(b.track.title.toLowerCase());
    });
    return matches;
  }

  ({double score, String line})? _bestLine(
    _LyricsEntry entry,
    String phrase,
    List<String> queryWords,
  ) {
    String? best;
    var bestScore = 0.0;
    for (var i = 0; i < entry.lines.length; i++) {
      final normalized = entry.normalizedLines[i];
      final words = entry.lineWords[i];
      if (words.isEmpty) continue;
      var score = 0.0;

      if (queryWords.length == 1) {
        final word = queryWords.first;
        final count = words.where((candidate) => candidate == word).length;
        if (count > 0) score = 55 + count.clamp(0, 3) * 2;
      } else if (normalized.contains(phrase)) {
        // The words appear together, in order, on one line.
        score = 100 - i * 0.05;
      } else {
        final span = _orderedSpan(words, queryWords);
        // Allow a couple of filler words, but not words scattered all over
        // the song in a different order.
        if (span != null && span <= queryWords.length + 3) {
          score = 75.0 - span;
        }
      }

      if (score > bestScore) {
        bestScore = score;
        best = entry.lines[i];
      }
    }

    if (queryWords.length > 1) {
      // A remembered line can wrap in the lyrics file or be separated by an
      // ad-lib. Accept the words in order across the whole song, but keep the
      // window tight so unrelated words don't bring a song back.
      if (entry.normalizedText.contains(phrase)) {
        if (bestScore < 90) {
          bestScore = 90;
          best = _displayLine(entry, queryWords);
        }
      } else {
        final span = _orderedSpan(entry.allWords, queryWords);
        if (span != null && span <= queryWords.length + 8) {
          final score = 65.0 - span;
          if (score > bestScore) {
            bestScore = score;
            best = _displayLine(entry, queryWords);
          }
        }
      }
    }
    return best == null ? null : (score: bestScore, line: best);
  }

  String _displayLine(_LyricsEntry entry, List<String> queryWords) {
    for (var i = 0; i < entry.lineWords.length; i++) {
      if (entry.lineWords[i].any(
        (word) => _matchesToken(word, queryWords.first),
      )) {
        return entry.lines[i];
      }
    }
    return entry.lines.first;
  }

  /// Position of the first run where all [query] words appear in order,
  /// measured in words. Null when they do not appear in that order.
  int? _orderedSpan(List<String> words, List<String> query) {
    for (var start = 0; start < words.length; start++) {
      if (!_matchesToken(words[start], query.first)) continue;
      var queryIndex = 1;
      var end = start;
      for (
        var i = start + 1;
        i < words.length && queryIndex < query.length;
        i++
      ) {
        if (_matchesToken(words[i], query[queryIndex])) {
          queryIndex++;
          end = i;
        }
      }
      if (queryIndex == query.length) return end - start + 1;
    }
    return null;
  }

  bool _matchesToken(String word, String query) =>
      word == query || (query.length >= 4 && _close(word, query));

  bool _close(String a, String b) {
    if ((a.length - b.length).abs() > 1) return false;
    if (a == b) return true;
    final aChars = a.split('');
    final bChars = b.split('');
    var i = 0;
    var j = 0;
    var edits = 0;
    while (i < aChars.length && j < bChars.length) {
      if (aChars[i] == bChars[j]) {
        i++;
        j++;
        continue;
      }
      edits++;
      if (edits > 1) return false;
      if (aChars.length > bChars.length) {
        i++;
      } else if (bChars.length > aChars.length) {
        j++;
      } else {
        i++;
        j++;
      }
    }
    if (i < aChars.length || j < bChars.length) edits++;
    return edits <= 1;
  }

  @override
  void dispose() {
    _webDebounce?.cancel();
    _webRequest++;
    _saveTimer?.cancel();
    unawaited(_save());
    super.dispose();
  }
}

final lyricsWebSearchProvider = Provider<LyricsWebSearch>(
  (ref) => LyricsComService(),
);

/// Tests can replace the catalog lookup used for web lyric results.
final lyricsWebTrackResolverProvider = Provider<WebTrackResolver?>(
  (ref) => null,
);

final lyricsSearchProvider =
    StateNotifierProvider<LyricsSearchController, LyricsSearchState>((ref) {
      return LyricsSearchController(
        ref,
        ref.read(lyricsWebSearchProvider),
        ref.read(lyricsWebTrackResolverProvider),
      );
    });

/// Whether the search page is looking through lyrics instead of song names.
final lyricsSearchModeProvider = StateProvider<bool>((ref) => false);
