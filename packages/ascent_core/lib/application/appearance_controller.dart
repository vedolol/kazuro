import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sync_controller.dart';

enum SurfaceMaterial { solid, frosted }

enum InterfaceDensity { compact, comfortable, spacious }

enum DockPosition { top, bottom }

enum NavigationPosition { leading, trailing }

@immutable
class AppearanceSettings {
  final SurfaceMaterial material;
  final double blur;
  final double surfaceOpacity;
  final double cornerRadius;
  final double artworkRadius;
  final InterfaceDensity density;
  final DockPosition playerPosition;
  final NavigationPosition navigationPosition;
  final bool reduceMotion;

  const AppearanceSettings({
    this.material = SurfaceMaterial.solid,
    this.blur = 18,
    this.surfaceOpacity = 0.82,
    this.cornerRadius = 12,
    this.artworkRadius = 6,
    this.density = InterfaceDensity.comfortable,
    this.playerPosition = DockPosition.bottom,
    this.navigationPosition = NavigationPosition.leading,
    this.reduceMotion = false,
  });

  static const defaults = AppearanceSettings();

  bool get isFrosted => material == SurfaceMaterial.frosted;

  VisualDensity get visualDensity => switch (density) {
    InterfaceDensity.compact => VisualDensity.compact,
    InterfaceDensity.comfortable => VisualDensity.standard,
    InterfaceDensity.spacious => VisualDensity.comfortable,
  };

  /// Scales the app's row heights and paddings. [visualDensity] only reaches
  /// Material widgets, so the desktop shell reads this for its own layout.
  double get spacing => switch (density) {
    InterfaceDensity.compact => 0.9,
    InterfaceDensity.comfortable => 1,
    InterfaceDensity.spacious => 1.12,
  };

  double radius([double scale = 1]) => (cornerRadius * scale).clamp(0, 36);

  Duration motion(Duration duration) => reduceMotion ? Duration.zero : duration;

  AppearanceSettings copyWith({
    SurfaceMaterial? material,
    double? blur,
    double? surfaceOpacity,
    double? cornerRadius,
    double? artworkRadius,
    InterfaceDensity? density,
    DockPosition? playerPosition,
    NavigationPosition? navigationPosition,
    bool? reduceMotion,
  }) => AppearanceSettings(
    material: material ?? this.material,
    blur: blur ?? this.blur,
    surfaceOpacity: surfaceOpacity ?? this.surfaceOpacity,
    cornerRadius: cornerRadius ?? this.cornerRadius,
    artworkRadius: artworkRadius ?? this.artworkRadius,
    density: density ?? this.density,
    playerPosition: playerPosition ?? this.playerPosition,
    navigationPosition: navigationPosition ?? this.navigationPosition,
    reduceMotion: reduceMotion ?? this.reduceMotion,
  );

  Map<String, Object> toJson() => {
    'material': material.name,
    'blur': blur,
    'surfaceOpacity': surfaceOpacity,
    'cornerRadius': cornerRadius,
    'artworkRadius': artworkRadius,
    'density': density.name,
    'playerPosition': playerPosition.name,
    'navigationPosition': navigationPosition.name,
    'reduceMotion': reduceMotion,
  };

  factory AppearanceSettings.fromJson(Object? value) {
    if (value is! Map) return defaults;
    T enumValue<T extends Enum>(List<T> values, String key, T fallback) {
      final name = value[key];
      return values.where((item) => item.name == name).firstOrNull ?? fallback;
    }

    double number(String key, double fallback, double min, double max) {
      final raw = value[key];
      return raw is num ? raw.toDouble().clamp(min, max) : fallback;
    }

    return AppearanceSettings(
      material: enumValue(
        SurfaceMaterial.values,
        'material',
        defaults.material,
      ),
      blur: number('blur', defaults.blur, 0, 40),
      surfaceOpacity: number(
        'surfaceOpacity',
        defaults.surfaceOpacity,
        0.35,
        1,
      ),
      cornerRadius: number('cornerRadius', defaults.cornerRadius, 0, 28),
      artworkRadius: number('artworkRadius', defaults.artworkRadius, 0, 20),
      density: enumValue(InterfaceDensity.values, 'density', defaults.density),
      playerPosition: enumValue(
        DockPosition.values,
        'playerPosition',
        defaults.playerPosition,
      ),
      navigationPosition: enumValue(
        NavigationPosition.values,
        'navigationPosition',
        defaults.navigationPosition,
      ),
      reduceMotion: value['reduceMotion'] is bool
          ? value['reduceMotion'] as bool
          : defaults.reduceMotion,
    );
  }
}

class AppearanceController extends StateNotifier<AppearanceSettings> {
  AppearanceController(this._ref)
    : super(_preloaded ?? AppearanceSettings.defaults) {
    _load();
  }

  static const _pref = 'ascent_appearance_v1';
  final Ref _ref;
  SharedPreferences? _prefs;

  static AppearanceSettings? _preloaded;
  static Future<void>? _preloading;

  /// The saved profile when [preload] has finished, for applying the window
  /// effects before the window is first shown.
  static AppearanceSettings? get preloaded => _preloaded;

  /// Reads the saved profile before the first frame. Without this, the app
  /// starts with the default solid style for a moment and then switches to
  /// the user's frosted-glass look.
  static Future<void> preload() {
    return _preloading ??= _readSaved().then((saved) {
      _preloaded = saved;
    });
  }

  static Future<AppearanceSettings> _readSaved() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_pref);
      return saved == null
          ? AppearanceSettings.defaults
          : AppearanceSettings.fromJson(jsonDecode(saved));
    } catch (_) {
      return AppearanceSettings.defaults;
    }
  }

  Future<void> _load() async {
    SharedPreferences prefs;
    try {
      prefs = _prefs = await SharedPreferences.getInstance();
    } catch (_) {
      return;
    }
    try {
      final saved = prefs.getString(_pref);
      if (saved != null) {
        state = AppearanceSettings.fromJson(jsonDecode(saved));
      }
    } catch (_) {}
    _ref
        .read(syncControllerProvider.notifier)
        .syncValue(
          'appearance',
          read: () => state.toJson(),
          apply: (value) {
            state = AppearanceSettings.fromJson(value);
            _save();
          },
        );
  }

  Future<void> _save() async {
    await _prefs?.setString(_pref, jsonEncode(state.toJson()));
  }

  void update(AppearanceSettings next) {
    state = next;
    _save();
    _ref.read(syncControllerProvider.notifier).valueChanged();
  }

  void reset() => update(AppearanceSettings.defaults);
}

final appearanceSettingsProvider =
    StateNotifierProvider<AppearanceController, AppearanceSettings>(
      (ref) => AppearanceController(ref),
    );
