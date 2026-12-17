import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../domain/models/lyric_models.dart';
import '../../domain/models/music_track.dart';

/// Word-by-word synced lyrics from NetEase Cloud Music ("YRC" format), which
/// covers many popular songs that LRCLIB only has line timing for.
class NeteaseLyricsService {
  final Dio _dio;

  NeteaseLyricsService({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: 'https://music.163.com/api',
              connectTimeout: const Duration(seconds: 6),
              receiveTimeout: const Duration(seconds: 8),
              headers: {
                'User-Agent': 'Mozilla/5.0',
                'Referer': 'https://music.163.com/',
              },
            ),
          );

  /// Word-synced lyrics for [track], or null when no confident match exists.
  Future<LyricsDocument?> fetchWordSynced(MusicTrack track) async {
    try {
      final title = _norm(_stripBrackets(track.title));
      final artist = _norm(track.artist);
      final search = await _dio.get(
        '/search/get',
        queryParameters: {
          's': '${_stripBrackets(track.title)} ${track.artist}',
          'type': 1,
          'limit': 10,
        },
      );
      final result = _json(search.data)['result'];
      final songs =
          (result is Map ? result['songs'] : null) as List<dynamic>? ?? [];

      final candidates =
          songs.cast<Map<String, dynamic>>().where((song) {
            final name = _norm(_stripBrackets(song['name'] as String? ?? ''));
            final artists = (song['artists'] as List<dynamic>? ?? []).map(
              (a) =>
                  _norm((a as Map<String, dynamic>)['name'] as String? ?? ''),
            );
            final durationMs = (song['duration'] as num?)?.toInt() ?? 0;
            final closeLength =
                track.duration == Duration.zero ||
                (durationMs - track.duration.inMilliseconds).abs() <= 15000;
            return name == title &&
                artists.any(
                  (a) =>
                      a.isNotEmpty &&
                      (artist.contains(a) || a.contains(artist)),
                ) &&
                closeLength;
          }).toList()..sort((a, b) {
            int diff(Map<String, dynamic> s) =>
                ((s['duration'] as num).toInt() - track.duration.inMilliseconds)
                    .abs();
            return diff(a).compareTo(diff(b));
          });

      for (final song in candidates.take(2)) {
        final lyric = await _dio.get(
          '/song/lyric',
          queryParameters: {'id': song['id'], 'lv': 1, 'yv': 1},
        );
        final yrcObj = _json(lyric.data)['yrc'];
        final yrc = yrcObj is Map ? yrcObj['lyric'] as String? : null;
        if (yrc == null || yrc.isEmpty) continue;
        final doc = parseYrc(yrc);
        if (doc.lines.length >= 4) return doc;
      }
    } catch (e) {
      debugPrint('[NeteaseLyricsService] ${track.title}: $e');
    }
    return null;
  }

  /// NetEase sends JSON as text/plain, so Dio may hand back a string.
  static Map<String, dynamic> _json(Object? data) {
    if (data is Map<String, dynamic>) return data;
    if (data is String) {
      final decoded = jsonDecode(data);
      if (decoded is Map<String, dynamic>) return decoded;
    }
    return const {};
  }

  static String _stripBrackets(String s) =>
      s.replaceAll(RegExp(r'\s*[\(\[].*?[\)\]]'), '').trim();

  static String _norm(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();

  static final _lineRegex = RegExp(r'^\[(\d+),(\d+)\](.*)$');
  static final _wordRegex = RegExp(r'\((\d+),(\d+),\d+\)([^(]*)');
  static final _cjk = RegExp(r'[぀-ヿ㐀-鿿가-힯]');

  /// Parses YRC: `[lineStartMs,lineDurMs](wordStartMs,wordDurMs,0)word ...`
  @visibleForTesting
  static LyricsDocument parseYrc(String yrc) {
    final lines = <LyricLine>[];
    for (final raw in yrc.split('\n')) {
      final m = _lineRegex.firstMatch(raw.trim());
      if (m == null) continue;
      final words = <LyricWord>[];
      for (final w in _wordRegex.allMatches(m.group(3)!)) {
        final text = w.group(3)!.trim();
        if (text.isEmpty) continue;
        final start = Duration(milliseconds: int.parse(w.group(1)!));
        words.add(
          LyricWord(
            text: text,
            startTime: start,
            endTime: start + Duration(milliseconds: int.parse(w.group(2)!)),
          ),
        );
      }
      if (words.isEmpty) continue;
      final text = words.map((w) => w.text).join(' ');
      // Skip credit lines such as "作词 : ..." (lyricist / composer / producer)
      if (_cjk.hasMatch(text) && (text.contains(':') || text.contains('：')))
        continue;
      final start = Duration(milliseconds: int.parse(m.group(1)!));
      lines.add(
        LyricLine(
          startTime: start,
          endTime: start + Duration(milliseconds: int.parse(m.group(2)!)),
          rawText: text,
          words: words,
        ),
      );
    }
    lines.sort((a, b) => a.startTime.compareTo(b.startTime));
    return LyricsDocument(lines: lines, isEnhancedWordSynced: lines.isNotEmpty);
  }
}

final _cjkChars = RegExp(r'[぀-ヿ㐀-鿿가-힯]');
final _creditLine = RegExp(
  r'^(written|composed|produced|lyrics|music|arranged|mixed|mastered|vocals?)( by)?\s*[:：]|[:：]\s*$|：',
  caseSensitive: false,
);

String _decodeEntities(String s) => s
    .replaceAll('&apos;', "'")
    .replaceAll('&#39;', "'")
    .replaceAll('&quot;', '"')
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&amp;', '&');

/// Removes header/credit lines word-lyrics sources add (titles, "Written by",
/// Chinese metadata) and decodes HTML entities in the words.
LyricsDocument sanitizeWordLyrics(
  LyricsDocument doc, {
  required String title,
  required String artist,
}) {
  final songIsCjk = _cjkChars.hasMatch(title);
  final titleWords = _wordSet(
    title.replaceAll(RegExp(r'\s*[\(\[].*?[\)\]]'), ''),
  );
  final artistWords = _wordSet(artist);
  final lines = <LyricLine>[];
  for (final line in doc.lines) {
    final text = _decodeEntities(line.rawText);
    if (!songIsCjk && _cjkChars.hasMatch(text)) continue;
    if (_creditLine.hasMatch(text)) continue;
    // "Title - Artist" header line
    final words0 = _wordSet(text);
    if (text.contains(' - ') &&
        words0.containsAll(titleWords) &&
        words0.intersection(artistWords).isNotEmpty)
      continue;
    final words = [
      for (final w in line.words)
        LyricWord(
          text: _decodeEntities(w.text),
          startTime: w.startTime,
          endTime: w.endTime,
        ),
    ];
    lines.add(
      LyricLine(
        startTime: line.startTime,
        endTime: line.endTime,
        rawText: text,
        words: words,
      ),
    );
  }
  return LyricsDocument(
    lines: lines,
    isEnhancedWordSynced: doc.isEnhancedWordSynced,
  );
}

/// Share of words two lines have in common (0..1).
double _lineSimilarity(Set<String> a, Set<String> b) {
  if (a.isEmpty || b.isEmpty) return 0;
  return a.intersection(b).length / (a.length > b.length ? a.length : b.length);
}

Set<String> _wordSet(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r"[^\p{L}\p{N}\s]+", unicode: true), '')
    .split(RegExp(r'\s+'))
    .where((w) => w.isNotEmpty)
    .toSet();

/// Shifts word-synced lyrics onto the timing of line-synced lyrics for the
/// same recording (sources often have different releases), and rejects them
/// if too few lines match — a sign it is a different song. Lines match when
/// most of their words agree, since transcriptions differ slightly.
LyricsDocument? alignWordLyrics(
  LyricsDocument words,
  LyricsDocument reference,
) {
  if (reference.lines.isEmpty) return words;

  final refs = [
    for (final l in reference.lines)
      (words: _wordSet(l.rawText), start: l.startTime, text: l.rawText),
  ];
  final offsets = <int>[];
  final matchedText = <int, String>{};
  for (var i = 0; i < words.lines.length; i++) {
    final line = words.lines[i];
    final mine = _wordSet(line.rawText);
    if (mine.length < 2) continue;
    ({Set<String> words, Duration start, String text})? best;
    for (final ref in refs) {
      if (_lineSimilarity(mine, ref.words) < 0.6) continue;
      // Nearest occurrence handles repeated chorus lines
      if (best == null ||
          (ref.start - line.startTime).abs() <
              (best.start - line.startTime).abs())
        best = ref;
    }
    if (best != null) {
      offsets.add((best.start - line.startTime).inMilliseconds);
      matchedText[i] = best.text;
    }
  }
  if (offsets.length < 3 || offsets.length < words.lines.length * 0.25)
    return null;

  offsets.sort();
  var shift = Duration(milliseconds: offsets[offsets.length ~/ 2]);
  if (shift.inMilliseconds.abs() < 150) shift = Duration.zero;

  return LyricsDocument(
    isEnhancedWordSynced: true,
    lines: [
      for (var i = 0; i < words.lines.length; i++)
        _shiftAndUncensor(words.lines[i], shift, matchedText[i]),
    ],
  );
}

/// Moves a line by [shift] and fills in words a source starred out ("****")
/// from the matching line of the reference lyrics.
LyricLine _shiftAndUncensor(
  LyricLine line,
  Duration shift,
  String? referenceText,
) {
  final refWords =
      referenceText
          ?.split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .toList() ??
      const <String>[];
  final words = <LyricWord>[];
  for (var k = 0; k < line.words.length; k++) {
    final w = line.words[k];
    var text = w.text;
    if (text.contains('*') && refWords.isNotEmpty) {
      // Same word count: positions line up. Otherwise use the word at the
      // same position if it starts with the same letter.
      final candidate = k < refWords.length ? refWords[k] : null;
      final sameCount = refWords.length == line.words.length;
      if (candidate != null &&
          (sameCount ||
              candidate.toLowerCase().startsWith(
                text.replaceAll('*', '').toLowerCase(),
              ))) {
        text = candidate;
      }
    }
    words.add(
      LyricWord(
        text: text,
        startTime: w.startTime + shift,
        endTime: w.endTime + shift,
      ),
    );
  }
  return LyricLine(
    startTime: line.startTime + shift,
    endTime: line.endTime + shift,
    rawText: words.map((w) => w.text).join(' '),
    words: words,
  );
}
