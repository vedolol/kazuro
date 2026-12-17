import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:palette_generator/palette_generator.dart';

import '../../application/appearance_controller.dart';
import '../constants/app_constants.dart';
import '../../domain/models/music_track.dart';

@immutable
class DynamicThemeState {
  final Color dominantColor;
  final Color vibrantColor;
  final Color mutedColor;
  final Color accentColor;
  final Color secondaryAccent;
  final Color glowColor;
  final bool isExtracted;

  const DynamicThemeState({
    required this.dominantColor,
    required this.vibrantColor,
    required this.mutedColor,
    required this.accentColor,
    required this.secondaryAccent,
    required this.glowColor,
    this.isExtracted = false,
  });

  static DynamicThemeState get fallback => DynamicThemeState(
    dominantColor: AppConstants.surface,
    vibrantColor: AppConstants.defaultAccent,
    mutedColor: AppConstants.textSecondary,
    accentColor: AppConstants.defaultAccent,
    secondaryAccent: AppConstants.textSecondary,
    glowColor: Color(0x00000000),
    isExtracted: false,
  );

  DynamicThemeState copyWith({
    Color? dominantColor,
    Color? vibrantColor,
    Color? mutedColor,
    Color? accentColor,
    Color? secondaryAccent,
    Color? glowColor,
    bool? isExtracted,
  }) {
    return DynamicThemeState(
      dominantColor: dominantColor ?? this.dominantColor,
      vibrantColor: vibrantColor ?? this.vibrantColor,
      mutedColor: mutedColor ?? this.mutedColor,
      accentColor: accentColor ?? this.accentColor,
      secondaryAccent: secondaryAccent ?? this.secondaryAccent,
      glowColor: glowColor ?? this.glowColor,
      isExtracted: isExtracted ?? this.isExtracted,
    );
  }
}

class DynamicThemeController extends StateNotifier<DynamicThemeState> {
  DynamicThemeController(this._ref) : super(DynamicThemeState.fallback);

  static const _transitionDuration = Duration(milliseconds: 700);

  static final Map<String, DynamicThemeState> _cache = {};

  final Ref _ref;
  Timer? _transition;
  int _request = 0;

  bool _sameColors(DynamicThemeState a, DynamicThemeState b) =>
      a.dominantColor == b.dominantColor &&
      a.vibrantColor == b.vibrantColor &&
      a.mutedColor == b.mutedColor &&
      a.accentColor == b.accentColor &&
      a.secondaryAccent == b.secondaryAccent &&
      a.glowColor == b.glowColor;

  /// Eases every color into [next]. All widgets watching the provider animate
  /// together, so switching songs doesn't snap the whole app to new colors.
  void _setTheme(DynamicThemeState next, {bool animate = true}) {
    _transition?.cancel();
    _transition = null;
    if (_sameColors(state, next)) return;
    if (!animate || _ref.read(appearanceSettingsProvider).reduceMotion) {
      state = next;
      return;
    }

    final from = state;
    final stopwatch = Stopwatch()..start();
    _transition = Timer.periodic(const Duration(milliseconds: 16), (timer) {
      final t =
          (stopwatch.elapsedMilliseconds / _transitionDuration.inMilliseconds)
              .clamp(0.0, 1.0);
      if (t >= 1) {
        timer.cancel();
        _transition = null;
        state = next;
        return;
      }
      final eased = Curves.easeInOutCubic.transform(t);
      state = DynamicThemeState(
        dominantColor: Color.lerp(
          from.dominantColor,
          next.dominantColor,
          eased,
        )!,
        vibrantColor: Color.lerp(from.vibrantColor, next.vibrantColor, eased)!,
        mutedColor: Color.lerp(from.mutedColor, next.mutedColor, eased)!,
        accentColor: Color.lerp(from.accentColor, next.accentColor, eased)!,
        secondaryAccent: Color.lerp(
          from.secondaryAccent,
          next.secondaryAccent,
          eased,
        )!,
        glowColor: Color.lerp(from.glowColor, next.glowColor, eased)!,
        isExtracted: next.isExtracted,
      );
    });
  }

  Future<void> updateFromTrack(MusicTrack? track) async {
    final request = ++_request;
    if (track == null) {
      _setTheme(DynamicThemeState.fallback);
      return;
    }

    final key = track.artUrl ?? track.localFilePath ?? track.id;
    if (_cache.containsKey(key)) {
      final cached = _cache[key]!;
      if (request == _request) _setTheme(cached);
      return;
    }

    ImageProvider? imageProvider;
    if (track.artUrl != null && track.artUrl!.isNotEmpty) {
      imageProvider = coverImageProvider(track.artUrl!);
    } else if (track.localFilePath != null &&
        File(track.localFilePath!).existsSync()) {
      imageProvider = FileImage(File(track.localFilePath!));
    }
    final newState = imageProvider == null
        ? null
        : await extractColors(imageProvider);
    // A newer song started while this cover was being read.
    if (request != _request) return;
    if (newState == null) {
      _setTheme(DynamicThemeState.fallback);
      return;
    }
    _cache[key] = newState;
    _setTheme(newState);
  }

  /// The colors of an image, or null if it can't be read.
  static Future<DynamicThemeState?> extractColors(ImageProvider image) async {
    try {
      final palette = await PaletteGenerator.fromImageProvider(
        image,
        maximumColorCount: 16,
        timeout: const Duration(seconds: 4),
      );

      final dominant =
          palette.dominantColor?.color ??
          DynamicThemeState.fallback.dominantColor;
      final vibrant =
          palette.vibrantColor?.color ??
          palette.lightVibrantColor?.color ??
          palette.darkVibrantColor?.color ??
          AppConstants.defaultAccent;
      final muted =
          palette.mutedColor?.color ??
          palette.lightMutedColor?.color ??
          AppConstants.textSecondary;

      final accent = accentFrom(vibrant);
      return DynamicThemeState(
        dominantColor: dominant,
        vibrantColor: vibrant,
        mutedColor: muted,
        accentColor: accent,
        secondaryAccent: accentFrom(muted),
        glowColor: accent.withOpacity(0.55),
        isExtracted: true,
      );
    } catch (e) {
      debugPrint('[DynamicTheme] Failed to extract palette: $e');
      return null;
    }
  }

  void reset() {
    _request++;
    _setTheme(DynamicThemeState.fallback);
  }

  @override
  void dispose() {
    _transition?.cancel();
    super.dispose();
  }
}

/// [c] as an accent: light and calm enough to read against the near-black
/// background.
Color accentFrom(Color c) {
  final hsl = HSLColor.fromColor(c);
  return hsl
      .withLightness(hsl.lightness.clamp(0.62, 0.78))
      .withSaturation(hsl.saturation.clamp(0.0, 0.75))
      .toColor();
}

/// An image from a URL, a data: URI (custom playlist covers) or a file.
ImageProvider? coverImageProvider(String source) {
  if (source.startsWith('data:image')) {
    try {
      return MemoryImage(
        base64Decode(source.substring(source.indexOf(',') + 1)),
      );
    } catch (_) {
      return null;
    }
  }
  if (source.startsWith('http')) return CachedNetworkImageProvider(source);
  final file = File(source);
  return file.existsSync() ? FileImage(file) : null;
}

/// The colors of any cover (playlist, album), for its page's header.
final coverColorsProvider = FutureProvider.family<DynamicThemeState?, String>((
  ref,
  source,
) async {
  final image = coverImageProvider(source);
  if (image == null) return null;
  return DynamicThemeController.extractColors(ResizeImage(image, width: 112));
});

final dynamicThemeProvider =
    StateNotifierProvider<DynamicThemeController, DynamicThemeState>((ref) {
      return DynamicThemeController(ref);
    });

/// A page's colors: [tone] for its header wash and [accent] for its Play
/// button, taken from its cover if it has one, else from [fallback].
({Color? tone, Color accent}) watchCoverColors(
  WidgetRef ref,
  String? coverUrl, {
  Color? fallback,
}) {
  final colors = coverUrl == null || coverUrl.isEmpty
      ? null
      : ref.watch(coverColorsProvider(coverUrl)).value;
  return (
    tone: colors?.dominantColor ?? fallback,
    accent:
        colors?.accentColor ??
        (fallback != null ? accentFrom(fallback) : AppConstants.textPrimary),
  );
}
