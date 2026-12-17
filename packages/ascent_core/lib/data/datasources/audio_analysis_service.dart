import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'ffmpeg_service.dart';

/// What [AudioAnalysisService] found out about a song.
typedef AudioAnalysis = ({
  /// Where the music starts, if the song opens with silence.
  Duration? leadingSilenceEnd,

  /// Where the silence at the end of the song starts, if it has any.
  Duration? trailingSilenceStart,

  /// Integrated loudness (LUFS) of a stretch from the middle of the song.
  double? loudness,
});

/// Measures silence and loudness with ffmpeg. The player's own audio
/// filters can't (media_kit's libmpv only ships an equalizer), so short
/// pieces of the song are analysed in the background as it starts: the
/// first seconds, a stretch from the middle and the end.
class AudioAnalysisService {
  final FfmpegService ffmpeg;

  AudioAnalysisService(this.ffmpeg);

  final Map<String, Future<AudioAnalysis?>> _cache = {};

  /// Analyses [source] (URL or file path) of a song lasting [duration].
  /// Results are cached per [key] (the track id). Null when ffmpeg isn't
  /// available or the analysis failed.
  Future<AudioAnalysis?> analyze(
    String key,
    String source,
    Duration duration, {
    required bool silence,
    required bool loudness,
  }) {
    final cacheKey = '$key|$silence|$loudness';
    return _cache[cacheKey] ??=
        _analyze(source, duration, silence: silence, loudness: loudness).then((
          r,
        ) {
          if (r == null) _cache.remove(cacheKey);
          return r;
        });
  }

  Future<AudioAnalysis?> _analyze(
    String source,
    Duration duration, {
    required bool silence,
    required bool loudness,
  }) async {
    final exe = await ffmpeg.find();
    if (exe == null || duration < const Duration(seconds: 20)) return null;
    final seconds = duration.inMilliseconds / 1000;
    final input = source.startsWith('file:')
        ? Uri.parse(source).toFilePath()
        : source;

    final tailStart = (seconds - 45).clamp(0.0, seconds);
    final middleStart = (seconds * 0.35).clamp(0.0, seconds);
    final results = await Future.wait([
      silence
          ? _run(exe, input, 0, 10, 'silencedetect=n=-50dB:d=0.4')
          : Future.value(''),
      silence
          ? _run(exe, input, tailStart, 50, 'silencedetect=n=-50dB:d=1.5')
          : Future.value(''),
      loudness
          ? _run(exe, input, middleStart, 30, 'ebur128=framelog=quiet')
          : Future.value(''),
    ]);
    if (results.every((r) => r == null)) return null;
    return (
      leadingSilenceEnd: leadingSilenceEnd(results[0] ?? ''),
      trailingSilenceStart: trailingSilenceStart(
        results[1] ?? '',
        offset: tailStart,
        duration: seconds,
      ),
      loudness: integratedLoudness(results[2] ?? ''),
    );
  }

  /// ffmpeg's log for [filter] over [length] seconds from [start].
  Future<String?> _run(
    String exe,
    String input,
    double start,
    double length,
    String filter,
  ) async {
    try {
      final result = await Process.run(
        exe,
        [
          '-hide_banner',
          '-nostats',
          '-loglevel',
          'info',
          if (start > 0) ...['-ss', start.toStringAsFixed(2)],
          '-t',
          length.toStringAsFixed(2),
          '-i',
          input,
          '-vn',
          '-af',
          filter,
          '-f',
          'null',
          '-',
        ],
        stderrEncoding: const Utf8Codec(allowMalformed: true),
      ).timeout(const Duration(seconds: 25));
      return result.exitCode == 0 ? result.stderr as String : null;
    } catch (e) {
      debugPrint('[AudioAnalysis] ffmpeg failed: $e');
      return null;
    }
  }

  static final _silenceStart = RegExp(r'silence_start: (-?[\d.]+)');
  static final _silenceEnd = RegExp(r'silence_end: (-?[\d.]+)');

  /// End of a silence that starts the song (only if it is one).
  @visibleForTesting
  static Duration? leadingSilenceEnd(String log) {
    final start = _silenceStart.firstMatch(log);
    final end = _silenceEnd.firstMatch(log);
    if (start == null || end == null) return null;
    if ((double.tryParse(start.group(1)!) ?? 1) > 0.05) return null;
    final seconds = double.tryParse(end.group(1)!);
    if (seconds == null || seconds < 0.4) return null;
    return Duration(milliseconds: (seconds * 1000).round());
  }

  /// Start of the silence that runs to the end of the song, in song time.
  @visibleForTesting
  static Duration? trailingSilenceStart(
    String log, {
    required double offset,
    required double duration,
  }) {
    final starts = _silenceStart.allMatches(log).toList();
    if (starts.isEmpty) return null;
    final last = starts.last;
    // A silence that ended again was a pause in the song
    final endAfter = _silenceEnd
        .allMatches(log)
        .where((m) => m.start > last.start)
        .firstOrNull;
    if (endAfter != null) {
      final end = double.tryParse(endAfter.group(1)!) ?? 0;
      if (offset + end < duration - 0.5) return null;
    }
    final seconds = offset + (double.tryParse(last.group(1)!) ?? -1);
    if (seconds <= 0 || duration - seconds < 1.5) return null;
    return Duration(milliseconds: (seconds * 1000).round());
  }

  /// "I: -9.3 LUFS" from ebur128's summary.
  @visibleForTesting
  static double? integratedLoudness(String log) {
    final match = RegExp(r'I:\s+(-?[\d.]+) LUFS').allMatches(log).lastOrNull;
    final value = double.tryParse(match?.group(1) ?? '');
    return value == null || value < -70 ? null : value;
  }
}
