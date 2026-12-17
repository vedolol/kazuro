import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../domain/models/lyric_models.dart';
import '../../domain/models/music_track.dart';

/// Word-by-word synced lyrics from Kugou ("KRC" format), which has much wider
/// coverage of Western songs than other free word-level sources.
class KugouLyricsService {
  final Dio _dio;

  KugouLyricsService({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: 'https://lyrics.kugou.com',
              connectTimeout: const Duration(seconds: 6),
              receiveTimeout: const Duration(seconds: 8),
              headers: {'User-Agent': 'Mozilla/5.0'},
              responseType: ResponseType.plain,
            ),
          );

  /// KRC payloads are XOR-ed with this fixed key, then zlib-compressed.
  static const _key = [
    64,
    71,
    97,
    119,
    94,
    50,
    116,
    71,
    81,
    54,
    49,
    45,
    206,
    210,
    110,
    105,
  ];

  /// Word-synced lyrics for [track], or null when no candidate matches its
  /// title and length closely enough.
  Future<LyricsDocument?> fetchWordSynced(MusicTrack track) async {
    try {
      final search = jsonDecode(
        (await _dio.get(
              '/search',
              queryParameters: {
                'ver': 1,
                'man': 'yes',
                'client': 'pc',
                'keyword': '${track.artist} - ${_stripBrackets(track.title)}',
                'duration': track.duration.inMilliseconds,
                'hash': '',
              },
            )).data
            as String,
      ) as Map<String, dynamic>;

      final title = _norm(_stripBrackets(track.title));
      final candidates = (search['candidates'] as List<dynamic>? ?? [])
          .cast<Map<String, dynamic>>()
          .where((c) {
            final durationMs = (c['duration'] as num?)?.toInt() ?? 0;
            final closeLength =
                (durationMs - track.duration.inMilliseconds).abs() <= 3000;
            return closeLength &&
                _norm(_stripBrackets(c['song'] as String? ?? '')) == title;
          });

      for (final c in candidates.take(2)) {
        final download = jsonDecode(
          (await _dio.get(
                '/download',
                queryParameters: {
                  'ver': 1,
                  'client': 'pc',
                  'id': c['id'],
                  'accesskey': c['accesskey'],
                  'fmt': 'krc',
                  'charset': 'utf8',
                },
              )).data
              as String,
        ) as Map<String, dynamic>;
        final content = download['content'] as String?;
        if (content == null || content.isEmpty) continue;
        final doc = parseKrc(decodeKrc(base64Decode(content)));
        if (doc.lines.length >= 4) return doc;
      }
    } catch (e) {
      debugPrint('[KugouLyricsService] ${track.title}: $e');
    }
    return null;
  }

  @visibleForTesting
  static String decodeKrc(List<int> bytes) {
    final payload = bytes.sublist(4); // "krc1" header
    final unxored = [
      for (var i = 0; i < payload.length; i++)
        payload[i] ^ _key[i % _key.length],
    ];
    return utf8.decode(ZLibCodec().decode(unxored), allowMalformed: true);
  }

  static final _lineRegex = RegExp(r'^\[(\d+),(\d+)\](.*)$');
  static final _wordRegex = RegExp(r'<(\d+),(\d+),\d+>([^<]*)');
  static final _cjk = RegExp(r'[぀-ヿ㐀-鿿가-힯]');

  /// Parses KRC: `[lineStartMs,lineDurMs]<offsetMs,durMs,0>word ...` where
  /// word offsets are relative to the line start.
  @visibleForTesting
  static LyricsDocument parseKrc(String krc) {
    final lines = <LyricLine>[];
    for (final raw in krc.split('\n')) {
      final m = _lineRegex.firstMatch(raw.trim());
      if (m == null) continue;
      final lineStart = Duration(milliseconds: int.parse(m.group(1)!));
      final words = <LyricWord>[];
      for (final w in _wordRegex.allMatches(m.group(3)!)) {
        final text = w.group(3)!.trim();
        if (text.isEmpty) continue;
        final start =
            lineStart + Duration(milliseconds: int.parse(w.group(1)!));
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
      // Skip credit lines such as "作词 : ..." (lyricist / composer)
      if (_cjk.hasMatch(text) && (text.contains(':') || text.contains('：')))
        continue;
      lines.add(
        LyricLine(
          startTime: lineStart,
          endTime: lineStart + Duration(milliseconds: int.parse(m.group(2)!)),
          rawText: text,
          words: words,
        ),
      );
    }
    lines.sort((a, b) => a.startTime.compareTo(b.startTime));
    return LyricsDocument(lines: lines, isEnhancedWordSynced: lines.isNotEmpty);
  }

  static String _stripBrackets(String s) =>
      s.replaceAll(RegExp(r'\s*[\(\[].*?[\)\]]'), '').trim();

  static String _norm(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();
}
