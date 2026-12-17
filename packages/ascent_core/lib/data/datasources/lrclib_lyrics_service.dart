import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/constants/app_constants.dart';
import '../../core/utils/elrc_word_parser.dart';
import '../../domain/models/lyric_models.dart';
import '../../domain/models/music_track.dart';

class LrclibLyricsService {
  final Dio _dio;

  LrclibLyricsService({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: AppConstants.lrclibBaseUrl,
              connectTimeout: const Duration(seconds: 6),
              receiveTimeout: const Duration(seconds: 8),
              headers: {
                'User-Agent': 'Kazuro (https://music.kazuro.lol)',
                'Accept': 'application/json',
              },
            ),
          );

  Future<LyricsDocument> fetchLyrics(MusicTrack track) async {
    // 1. Check local companion .lrc file first if track has one
    if (track.companionLrcPath != null &&
        File(track.companionLrcPath!).existsSync()) {
      try {
        final content = await File(track.companionLrcPath!).readAsString();
        final doc = ElrcWordParser.parse(
          content,
          trackDuration: track.duration,
        );
        if (doc.lines.isNotEmpty) {
          return doc;
        }
      } catch (e) {
        debugPrint('[LrclibLyricsService] Failed to read companion .lrc: $e');
      }
    }

    // 2. Query LRCLIB direct get endpoint
    try {
      final cleanTitle = _cleanTitle(track.title);
      final cleanArtist = _cleanArtist(track.artist);

      final response = await _dio.get(
        '/get',
        queryParameters: {
          'artist_name': cleanArtist,
          'track_name': cleanTitle,
          'duration': track.duration.inSeconds,
        },
      );

      if (response.statusCode == 200 && response.data != null) {
        final data = response.data as Map<String, dynamic>;
        final isInstrumental = data['instrumental'] == true;
        if (isInstrumental) {
          return LyricsDocument.instrumental;
        }

        final syncedLyrics = data['syncedLyrics'] as String?;
        if (syncedLyrics != null && syncedLyrics.isNotEmpty) {
          return ElrcWordParser.parse(
            syncedLyrics,
            trackDuration: track.duration,
          );
        }

        final plainLyrics = data['plainLyrics'] as String?;
        if (plainLyrics != null && plainLyrics.isNotEmpty) {
          return _plainLyrics(plainLyrics);
        }
      }
    } catch (_) {
      // Direct lookup failed; try search endpoint
    }

    // 3. Fallback to LRCLIB search endpoint
    try {
      final cleanQuery =
          '${_cleanArtist(track.artist)} ${_cleanTitle(track.title)}'.trim();
      final response = await _dio.get(
        '/search',
        queryParameters: {'q': cleanQuery},
      );

      if (response.statusCode == 200 && response.data != null) {
        final list = response.data as List<dynamic>?;
        if (list != null && list.isNotEmpty) {
          for (final item in list) {
            final map = item as Map<String, dynamic>;
            if (map['instrumental'] == true) {
              return LyricsDocument.instrumental;
            }
            final synced = map['syncedLyrics'] as String?;
            if (synced != null && synced.isNotEmpty) {
              return ElrcWordParser.parse(
                synced,
                trackDuration: track.duration,
              );
            }
          }
        }
      }
    } catch (e) {
      debugPrint('[LrclibLyricsService] Search lyrics failed: $e');
    }

    // 4. Return empty if no real lyrics exist for this song
    return LyricsDocument.empty;
  }

  String _cleanTitle(String title) {
    return title
        .replaceAll(
          RegExp(
            r'\(.*?(remix|feat|ft|mix|version|edit).*?\)',
            caseSensitive: false,
          ),
          '',
        )
        .replaceAll(RegExp(r'\[.*?\]'), '')
        .trim();
  }

  String _cleanArtist(String artist) {
    return artist
        .replaceAll(
          RegExp(r'\s*(feat\.|ft\.|&|vs\.).*', caseSensitive: false),
          '',
        )
        .trim();
  }

  /// Plain lyrics have no timing, so they are kept as static text rather
  /// than given made-up timestamps.
  LyricsDocument _plainLyrics(String plain) {
    final lines = plain
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    if (lines.isEmpty) return LyricsDocument.empty;
    return LyricsDocument(
      isSynced: false,
      lines: [
        for (final line in lines)
          LyricLine(
            startTime: Duration.zero,
            endTime: Duration.zero,
            rawText: line,
            words: const [],
          ),
      ],
    );
  }
}
