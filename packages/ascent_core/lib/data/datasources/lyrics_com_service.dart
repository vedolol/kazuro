import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

/// One song found by searching lyrics on the web, with the lines that matched.
@immutable
class WebLyricResult {
  final String id;
  final String title;
  final String artist;
  final String excerpt;
  final String url;

  const WebLyricResult({
    required this.id,
    required this.title,
    required this.artist,
    required this.excerpt,
    required this.url,
  });
}

/// Searches a site that understands "lyrics containing the term" queries.
abstract class LyricsWebSearch {
  Future<List<WebLyricResult>> search(String query);
}

/// Lyrics.com's public search page, used when the on-device lyric index does
/// not cover the whole world. Results are only metadata + an excerpt; the
/// player resolves the song when it is opened.
class LyricsComService implements LyricsWebSearch {
  LyricsComService({Dio? dio}) : _dio = dio ?? Dio();

  final Dio _dio;
  final Map<String, List<WebLyricResult>> _cache = {};

  static const _userAgent = 'Kazuro/1.0 (personal music player)';

  @override
  Future<List<WebLyricResult>> search(String query) async {
    final clean = query.trim();
    if (clean.isEmpty) return const [];
    final cached = _cache[clean.toLowerCase()];
    if (cached != null) return cached;

    try {
      final response = await _dio.get<String>(
        'https://www.lyrics.com/lyrics/${Uri.encodeComponent(clean)}',
        options: Options(
          responseType: ResponseType.plain,
          connectTimeout: const Duration(seconds: 10),
          sendTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 12),
          headers: {'User-Agent': _userAgent},
        ),
      );
      final results = parseLyricsComResults(response.data ?? '', clean);
      if (_cache.length >= 30) _cache.remove(_cache.keys.first);
      _cache[clean.toLowerCase()] = results;
      return results;
    } catch (error) {
      debugPrint('[LyricsComService] Search failed: $error');
      return const [];
    }
  }
}

final _preBlock = RegExp(
  r'<pre([^>]*class="[^"]*lyric-body[^"]*"[^>]*)>([\s\S]*?)</pre>',
  caseSensitive: false,
);
final _onClick = RegExp(r"location\.href='([^']+)'", caseSensitive: false);
final _lyricId = RegExp(r'/(?:lyric-lf|lyric)/(\d+)/');

/// Pulls song name, artist and the highlighted lyric excerpt out of a
/// lyrics.com search page. Kept separate so it can be tested offline.
@visibleForTesting
List<WebLyricResult> parseLyricsComResults(String html, [String query = '']) {
  final words = query
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((word) => word.isNotEmpty)
      .toList();
  final results = <WebLyricResult>[];
  final seen = <String>{};
  for (final match in _preBlock.allMatches(html)) {
    final tag = match.group(1) ?? '';
    final href = _onClick.firstMatch(tag)?.group(1);
    if (href == null) continue;
    final uri = Uri.tryParse(href);
    if (uri == null) continue;
    final segments = uri.pathSegments;
    if (segments.length < 4) continue;
    final id = _lyricId.firstMatch(uri.path)?.group(1) ?? segments[1];
    final artist = _decodeSlug(segments[segments.length - 2]);
    final title = _decodeSlug(segments.last);
    if (artist.isEmpty || title.isEmpty) continue;
    final excerpt = _excerpt(match.group(2) ?? '', words);
    if (excerpt.isEmpty) continue;
    final key = '${title.toLowerCase()}|${artist.toLowerCase()}';
    if (!seen.add(key)) continue;
    results.add(
      WebLyricResult(
        id: id,
        title: title,
        artist: artist,
        excerpt: excerpt,
        url: href,
      ),
    );
    if (results.length >= 10) break;
  }
  return results;
}

String _decodeSlug(String slug) {
  try {
    return Uri.decodeComponent(slug.replaceAll('+', ' ')).trim();
  } catch (_) {
    return slug.replaceAll('+', ' ').trim();
  }
}

/// The lyric line(s) around the highlighted match, so a result shows the
/// words the user searched for instead of the first line of the song.
String _excerpt(String html, List<String> queryWords) {
  final lines = html.split(RegExp(r'\r?\n'));
  if (queryWords.isNotEmpty) {
    String best = '';
    var bestScore = 0;
    for (final line in lines) {
      final plain = _plainText(line);
      final lower = plain.toLowerCase();
      var score = 0;
      for (final word in queryWords) {
        if (lower.contains(word)) score++;
      }
      if (queryWords.length > 1 && lower.contains(queryWords.join(' '))) {
        score += 5;
      }
      if (score > bestScore) {
        bestScore = score;
        best = plain;
      }
    }
    if (bestScore > 0) return _truncate(best);
  }

  final hit = lines.indexWhere((line) => line.toLowerCase().contains('<em'));
  final text = hit >= 0 ? _plainText(lines[hit]) : _plainText(html);
  return _truncate(text);
}

String _truncate(String text) =>
    text.length > 180 ? '${text.substring(0, 177)}…' : text;

String _plainText(String html) {
  var text = html
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  text = text.replaceAllMapped(RegExp(r'&#(\d+);'), (match) {
    final code = int.tryParse(match.group(1) ?? '');
    return code == null ? match.group(0)! : String.fromCharCode(code);
  });
  const entities = {
    '&amp;': '&',
    '&quot;': '"',
    '&#039;': "'",
    '&#39;': "'",
    '&apos;': "'",
    '&lt;': '<',
    '&gt;': '>',
    '&nbsp;': ' ',
    '&hellip;': '…',
    '&mdash;': '—',
    '&ndash;': '–',
  };
  entities.forEach((entity, value) {
    text = text.replaceAll(entity, value);
  });
  return text;
}
