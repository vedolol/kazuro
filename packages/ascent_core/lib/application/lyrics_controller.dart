import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/repositories/unified_music_repository.dart';
import '../domain/models/lyric_models.dart';
import '../domain/models/music_track.dart';
import '../domain/repositories/i_music_repository.dart';
import 'lyrics_search_controller.dart';

/// Languages offered for lyric translation. Values are shown in the picker;
/// keys are Google Translate language codes.
const lyricTranslationLanguages = <String, String>{
  'en': 'English',
  'es': 'Español',
  'fr': 'Français',
  'de': 'Deutsch',
  'it': 'Italiano',
  'pt': 'Português',
  'ru': 'Русский',
  'uk': 'Українська',
  'pl': 'Polski',
  'tr': 'Türkçe',
  'ar': 'العربية',
  'hi': 'हिन्दी',
  'ja': '日本語',
  'ko': '한국어',
  'zh-CN': '中文（简体）',
  'zh-TW': '中文（繁體）',
  'id': 'Bahasa Indonesia',
  'vi': 'Tiếng Việt',
  'nl': 'Nederlands',
  'sv': 'Svenska',
  'el': 'Ελληνικά',
  'cs': 'Čeština',
  'ro': 'Română',
  'hu': 'Magyar',
  'fi': 'Suomi',
  'no': 'Norsk',
  'da': 'Dansk',
  'he': 'עברית',
  'th': 'ไทย',
  'fil': 'Filipino',
  'ms': 'Bahasa Melayu',
  'fa': 'فارسی',
  'ur': 'اردو',
  'bn': 'বাংলা',
  'sw': 'Kiswahili',
  'hr': 'Hrvatski',
  'sk': 'Slovenčina',
  'bg': 'Български',
  'sr': 'Српски',
  'lt': 'Lietuvių',
  'lv': 'Latviešu',
  'et': 'Eesti',
  'sl': 'Slovenščina',
  'ca': 'Català',
};

/// English names for the same languages, used by the picker's search and
/// shown under the native name. Searching "Polish" or "Polski" both work.
const lyricTranslationLanguageEnglish = <String, String>{
  'en': 'English',
  'es': 'Spanish',
  'fr': 'French',
  'de': 'German',
  'it': 'Italian',
  'pt': 'Portuguese',
  'ru': 'Russian',
  'uk': 'Ukrainian',
  'pl': 'Polish',
  'tr': 'Turkish',
  'ar': 'Arabic',
  'hi': 'Hindi',
  'ja': 'Japanese',
  'ko': 'Korean',
  'zh-CN': 'Chinese (Simplified)',
  'zh-TW': 'Chinese (Traditional)',
  'id': 'Indonesian',
  'vi': 'Vietnamese',
  'nl': 'Dutch',
  'sv': 'Swedish',
  'el': 'Greek',
  'cs': 'Czech',
  'ro': 'Romanian',
  'hu': 'Hungarian',
  'fi': 'Finnish',
  'no': 'Norwegian',
  'da': 'Danish',
  'he': 'Hebrew',
  'th': 'Thai',
  'fil': 'Filipino',
  'ms': 'Malay',
  'fa': 'Persian',
  'ur': 'Urdu',
  'bn': 'Bengali',
  'sw': 'Swahili',
  'hr': 'Croatian',
  'sk': 'Slovak',
  'bg': 'Bulgarian',
  'sr': 'Serbian',
  'lt': 'Lithuanian',
  'lv': 'Latvian',
  'et': 'Estonian',
  'sl': 'Slovenian',
  'ca': 'Catalan',
};

/// Languages whose native name, English name, or code contains [query].
/// An empty query returns every language.
List<MapEntry<String, String>> searchTranslationLanguages(String query) {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty) return lyricTranslationLanguages.entries.toList();
  return lyricTranslationLanguages.entries.where((entry) {
    final english = lyricTranslationLanguageEnglish[entry.key] ?? '';
    return entry.value.toLowerCase().contains(needle) ||
        english.toLowerCase().contains(needle) ||
        entry.key.toLowerCase().contains(needle);
  }).toList();
}

@immutable
class LyricsState {
  final LyricsDocument document;
  final bool isLoading;
  final String? error;
  final String? activeTrackId;
  final Map<int, String> translations;
  final bool showTranslation;
  final bool isTranslating;
  final String translationLanguage;

  const LyricsState({
    this.document = LyricsDocument.empty,
    this.isLoading = false,
    this.error,
    this.activeTrackId,
    this.translations = const {},
    this.showTranslation = false,
    this.isTranslating = false,
    this.translationLanguage = 'en',
  });

  bool get hasLyrics => document.lines.isNotEmpty;
  bool get isInstrumental => document.isInstrumental;

  /// Finds the active line index given the playback timestamp
  int getActiveLineIndex(Duration position) {
    if (document.lines.isEmpty) return -1;

    for (var i = 0; i < document.lines.length; i++) {
      final line = document.lines[i];
      if (position >= line.startTime && position < line.endTime) {
        return i;
      }
    }

    // If before first line
    if (position < document.lines.first.startTime) {
      return 0;
    }

    // If after last line
    if (position >= document.lines.last.startTime) {
      return document.lines.length - 1;
    }

    return -1;
  }

  LyricsState copyWith({
    LyricsDocument? document,
    bool? isLoading,
    String? error,
    String? activeTrackId,
    Map<int, String>? translations,
    bool? showTranslation,
    bool? isTranslating,
    String? translationLanguage,
  }) {
    return LyricsState(
      document: document ?? this.document,
      isLoading: isLoading ?? this.isLoading,
      error: error,
      activeTrackId: activeTrackId ?? this.activeTrackId,
      translations: translations ?? this.translations,
      showTranslation: showTranslation ?? this.showTranslation,
      isTranslating: isTranslating ?? this.isTranslating,
      translationLanguage: translationLanguage ?? this.translationLanguage,
    );
  }
}

class LyricsController extends StateNotifier<LyricsState> {
  final IMusicRepository _repo;
  final void Function(MusicTrack, LyricsDocument)? onLyricsLoaded;
  final Dio _dio = Dio();
  SharedPreferences? _prefs;

  static const _prefLanguage = 'ascent_lyrics_language';
  static const _prefShowTranslation = 'ascent_lyrics_show_translation';

  LyricsController(this._repo, {this.onLyricsLoaded})
    : super(const LyricsState()) {
    _restorePreferences();
  }

  Future<void> _restorePreferences() async {
    try {
      final prefs = _prefs = await SharedPreferences.getInstance();
      final language = prefs.getString(_prefLanguage);
      state = state.copyWith(
        translationLanguage:
            language != null && lyricTranslationLanguages.containsKey(language)
            ? language
            : state.translationLanguage,
        showTranslation: prefs.getBool(_prefShowTranslation) ?? false,
      );
    } catch (_) {}
  }

  Future<void> loadLyricsForTrack(MusicTrack track) async {
    if (state.activeTrackId == track.id && state.hasLyrics) {
      return;
    }

    state = state.copyWith(
      isLoading: true,
      activeTrackId: track.id,
      error: null,
    );

    try {
      final doc = await _repo.fetchLyrics(track);
      onLyricsLoaded?.call(track, doc);
      state = state.copyWith(
        document: doc,
        isLoading: false,
        translations: const {},
        isTranslating: false,
      );
      if (state.showTranslation) await _translate(doc);
    } catch (e) {
      debugPrint('[LyricsController] Error loading lyrics: $e');
      state = state.copyWith(
        isLoading: false,
        error: 'Unable to load lyrics for this track.',
      );
    }
  }

  Future<void> setShowTranslation(bool show) async {
    state = state.copyWith(showTranslation: show);
    await _prefs?.setBool(_prefShowTranslation, show);
    if (show &&
        state.translations.isEmpty &&
        state.document.lines.isNotEmpty &&
        !state.isTranslating) {
      await _translate(state.document);
    }
  }

  Future<void> setTranslationLanguage(String language) async {
    if (!lyricTranslationLanguages.containsKey(language) ||
        language == state.translationLanguage) {
      return;
    }
    state = state.copyWith(
      translationLanguage: language,
      translations: const {},
      isTranslating: false,
    );
    await _prefs?.setString(_prefLanguage, language);
    if (state.showTranslation && state.document.lines.isNotEmpty) {
      await _translate(state.document);
    }
  }

  Future<void> _translate(LyricsDocument doc) async {
    final lines = [
      for (final line in doc.lines)
        if (line.rawText.trim().isNotEmpty) line.rawText.trim(),
    ];
    if (lines.isEmpty) return;
    state = state.copyWith(isTranslating: true);
    try {
      final text = lines.join('\n');
      final uri = Uri.https('translate.googleapis.com', '/translate_a/single', {
        'client': 'gtx',
        'sl': 'auto',
        'tl': state.translationLanguage,
        'dt': 't',
        'q': text,
      });
      final response = await _dio
          .get<String>(
            uri.toString(),
            options: Options(responseType: ResponseType.plain),
          )
          .timeout(const Duration(seconds: 15));
      final decoded = jsonDecode(response.data ?? '[]');
      if (decoded is! List || decoded.isEmpty || decoded.first is! List) {
        throw StateError('Unexpected translation response');
      }
      final pieces = <String>[];
      for (final part in decoded.first as List) {
        if (part is List && part.isNotEmpty && part.first is String) {
          pieces.add(part.first as String);
        }
      }
      final translatedLines = pieces.join().split('\n');
      final originalIndices = [
        for (var i = 0; i < doc.lines.length; i++)
          if (doc.lines[i].rawText.trim().isNotEmpty) i,
      ];
      final translations = <int, String>{};
      for (
        var i = 0;
        i < originalIndices.length && i < translatedLines.length;
        i++
      ) {
        final translated = translatedLines[i].trim();
        if (translated.isNotEmpty)
          translations[originalIndices[i]] = translated;
      }
      state = state.copyWith(translations: translations, isTranslating: false);
    } catch (error) {
      debugPrint('[LyricsController] Translation failed: $error');
      state = state.copyWith(isTranslating: false);
    }
  }

  void clear() {
    state = const LyricsState();
  }
}

final lyricsControllerProvider =
    StateNotifierProvider<LyricsController, LyricsState>((ref) {
      final repo = ref.read(musicRepositoryProvider);
      return LyricsController(
        repo,
        onLyricsLoaded: ref
            .read(lyricsSearchProvider.notifier)
            .indexTrackLyrics,
      );
    });
