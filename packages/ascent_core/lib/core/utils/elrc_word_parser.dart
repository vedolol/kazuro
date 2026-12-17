import '../../domain/models/lyric_models.dart';

class ElrcWordParser {
  static final RegExp _lineTimeRegex = RegExp(
    r'^\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\]',
  );
  static final RegExp _wordTagRegex = RegExp(
    r'<(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?>',
  );

  /// Main entrypoint: Parses raw LRC text (enhanced or standard line-synced)
  /// into a structured [LyricsDocument].
  static LyricsDocument parse(String lrcContent, {Duration? trackDuration}) {
    if (lrcContent.trim().isEmpty) {
      return LyricsDocument.empty;
    }

    final rawLines = lrcContent.split(RegExp(r'\r?\n'));
    final parsedRawLines = <_TempLine>[];
    var isEnhanced = false;

    for (final raw in rawLines) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) continue;

      // Skip metadata tags like [ti: ...], [ar: ...], etc.
      if (RegExp(r'^\[[a-zA-Z]+:.*\]$').hasMatch(trimmed)) {
        continue;
      }

      final match = _lineTimeRegex.firstMatch(trimmed);
      if (match == null) continue;

      final min = int.parse(match.group(1)!);
      final sec = int.parse(match.group(2)!);
      final fracStr = match.group(3) ?? '0';
      final ms = _parseFractionToMs(fracStr);

      final lineStart = Duration(minutes: min, seconds: sec, milliseconds: ms);
      final lineContent = trimmed.substring(match.end).trim();

      if (_wordTagRegex.hasMatch(lineContent)) {
        isEnhanced = true;
      }

      parsedRawLines.add(_TempLine(startTime: lineStart, content: lineContent));
    }

    if (parsedRawLines.isEmpty) {
      return LyricsDocument.empty;
    }

    // Sort chronologically
    parsedRawLines.sort((a, b) => a.startTime.compareTo(b.startTime));

    final resultLines = <LyricLine>[];

    for (var i = 0; i < parsedRawLines.length; i++) {
      final current = parsedRawLines[i];
      final Duration lineEnd;

      if (i < parsedRawLines.length - 1) {
        final nextStart = parsedRawLines[i + 1].startTime;
        if (nextStart > current.startTime) {
          final diff = nextStart - current.startTime;
          lineEnd = diff > const Duration(seconds: 9)
              ? current.startTime + const Duration(seconds: 5)
              : nextStart;
        } else {
          lineEnd = current.startTime + const Duration(seconds: 4);
        }
      } else {
        // Last line
        if (trackDuration != null && trackDuration > current.startTime) {
          final remaining = trackDuration - current.startTime;
          lineEnd = remaining > const Duration(seconds: 10)
              ? current.startTime + const Duration(seconds: 6)
              : trackDuration;
        } else {
          lineEnd = current.startTime + const Duration(seconds: 5);
        }
      }

      final hasInlineWordTags = _wordTagRegex.hasMatch(current.content);
      final List<LyricWord> words;

      if (hasInlineWordTags) {
        // Exact native word-by-word timestamps
        words = _parseEnhancedWords(
          current.content,
          current.startTime,
          lineEnd,
        );
      } else {
        // Standard line-synced: do NOT guess word timestamps.
        // The whole line is rendered synchronously as requested by user.
        words = const [];
      }

      // Clean display text without inline tags and normalized whitespace
      final cleanText = current.content
          .replaceAll(_wordTagRegex, '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();

      resultLines.add(
        LyricLine(
          startTime: current.startTime,
          endTime: lineEnd,
          rawText: cleanText,
          words: words,
        ),
      );
    }

    return LyricsDocument(
      lines: resultLines,
      isEnhancedWordSynced: isEnhanced,
      rawLrc: lrcContent,
    );
  }

  /// Case A: Exact enhanced word tags: `<00:12.34> hello <00:13.00> world`
  static List<LyricWord> _parseEnhancedWords(
    String content,
    Duration lineStart,
    Duration lineEnd,
  ) {
    final words = <LyricWord>[];
    final matches = _wordTagRegex.allMatches(content).toList();

    if (matches.isEmpty) {
      return const [];
    }

    for (var i = 0; i < matches.length; i++) {
      final m = matches[i];
      final min = int.parse(m.group(1)!);
      final sec = int.parse(m.group(2)!);
      final fracStr = m.group(3) ?? '0';
      final ms = _parseFractionToMs(fracStr);
      final wordStart = Duration(minutes: min, seconds: sec, milliseconds: ms);

      final textStart = m.end;
      final textEnd = (i < matches.length - 1)
          ? matches[i + 1].start
          : content.length;
      final text = content.substring(textStart, textEnd).trim();

      final Duration wordEnd;
      if (i < matches.length - 1) {
        final nextM = matches[i + 1];
        final nMin = int.parse(nextM.group(1)!);
        final nSec = int.parse(nextM.group(2)!);
        final nFrac = nextM.group(3) ?? '0';
        final nMs = _parseFractionToMs(nFrac);
        wordEnd = Duration(minutes: nMin, seconds: nSec, milliseconds: nMs);
      } else {
        wordEnd = lineEnd > wordStart
            ? lineEnd
            : wordStart + const Duration(milliseconds: 600);
      }

      if (text.isNotEmpty) {
        words.add(
          LyricWord(
            text: text,
            startTime: wordStart,
            endTime: wordEnd > wordStart
                ? wordEnd
                : wordStart + const Duration(milliseconds: 300),
          ),
        );
      }
    }

    return words;
  }

  static int _parseFractionToMs(String frac) {
    if (frac.length == 1) return int.parse(frac) * 100;
    if (frac.length == 2) return int.parse(frac) * 10;
    if (frac.length >= 3) return int.parse(frac.substring(0, 3));
    return 0;
  }
}

class _TempLine {
  final Duration startTime;
  final String content;

  _TempLine({required this.startTime, required this.content});
}
