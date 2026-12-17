import 'package:flutter/foundation.dart';

@immutable
class LyricWord {
  final String text;
  final Duration startTime;
  final Duration endTime;

  const LyricWord({
    required this.text,
    required this.startTime,
    required this.endTime,
  });

  Duration get duration => endTime - startTime;

  double getProgress(Duration currentPosition) {
    final total = duration.inMilliseconds;
    if (total <= 0) {
      // Some KRC/YRC files mark punctuation or very short pickup words with
      // zero duration. Give those a tiny animation instead of flashing them
      // fully highlighted in one frame.
      if (currentPosition <= startTime) return 0.0;
      final elapsed = (currentPosition - startTime).inMilliseconds;
      return (elapsed / 160.0).clamp(0.0, 1.0);
    }
    if (currentPosition <= startTime) return 0.0;
    if (currentPosition >= endTime) return 1.0;
    final elapsed = currentPosition.inMilliseconds - startTime.inMilliseconds;
    return (elapsed / total).clamp(0.0, 1.0);
  }

  bool isCurrent(Duration position) {
    return position >= startTime && position < endTime;
  }

  bool isPassed(Duration position) {
    return position >= endTime;
  }

  @override
  String toString() => 'LyricWord("$text", $startTime->$endTime)';
}

@immutable
class LyricLine {
  final Duration startTime;
  final Duration endTime;
  final String rawText;
  final List<LyricWord> words;

  const LyricLine({
    required this.startTime,
    required this.endTime,
    required this.rawText,
    required this.words,
  });

  Duration get duration => endTime - startTime;

  bool isCurrent(Duration position) {
    return position >= startTime && position < endTime;
  }

  bool isPassed(Duration position) {
    return position >= endTime;
  }

  bool get isEnhanced => words.isNotEmpty;

  double getProgress(Duration currentPosition) {
    if (currentPosition <= startTime) return 0.0;
    if (currentPosition >= endTime) return 1.0;
    final total = duration.inMilliseconds;
    if (total <= 0) return 1.0;
    final elapsed = currentPosition.inMilliseconds - startTime.inMilliseconds;
    return (elapsed / total).clamp(0.0, 1.0);
  }

  @override
  String toString() =>
      'LyricLine($startTime->$endTime, "$rawText", words: ${words.length})';
}

@immutable
class LyricsDocument {
  final List<LyricLine> lines;
  final bool isEnhancedWordSynced;
  final bool isInstrumental;
  final String? rawLrc;

  /// False for plain lyrics without any timing; those are shown as static text.
  final bool isSynced;

  const LyricsDocument({
    required this.lines,
    this.isEnhancedWordSynced = false,
    this.isInstrumental = false,
    this.rawLrc,
    this.isSynced = true,
  });

  static const empty = LyricsDocument(lines: []);
  static const instrumental = LyricsDocument(lines: [], isInstrumental: true);
}
