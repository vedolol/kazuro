import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/theme/kazuro_palette.dart';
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

  /// The interface's colours: gradients start at [mainColor] and fade
  /// towards [secondColor] over [backgroundColor].
  final Color mainColor;
  final Color secondColor;
  final Color backgroundColor;

  /// How bright the background glows are (0 turns them off).
  final double glow;

  /// Tint the glows with the playing song's cover instead of the palette.
  final bool followSong;

  /// Use the classic ascent.music desktop layout (left sidebar, right pane,
  /// flat bottom player bar, no top tabs).
  final bool legacyUi;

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
    this.mainColor = const Color(0xFF2563EB),
    this.secondColor = const Color(0xFF0EA5E9),
    this.backgroundColor = const Color(0xFF030407),
    this.glow = 1,
    this.followSong = false,
    this.legacyUi = false,
  });

  KazuroPalette get palette => KazuroPalette(
    main: mainColor,
    second: secondColor,
    background: backgroundColor,
  );

  AppearanceSettings withPalette(KazuroPalette palette) => copyWith(
    mainColor: palette.main,
    secondColor: palette.second,
    backgroundColor: palette.background,
  );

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
    Color? mainColor,
    Color? secondColor,
    Color? backgroundColor,
    double? glow,
    bool? followSong,
    bool? legacyUi,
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
    mainColor: mainColor ?? this.mainColor,
    secondColor: secondColor ?? this.secondColor,
    backgroundColor: backgroundColor ?? this.backgroundColor,
    glow: glow ?? this.glow,
    followSong: followSong ?? this.followSong,
    legacyUi: legacyUi ?? this.legacyUi,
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
    'mainColor': mainColor.value,
    'secondColor': secondColor.value,
    'backgroundColor': backgroundColor.value,
    'glow': glow,
    'followSong': followSong,
    'legacyUi': legacyUi,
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

    Color color(String key, Color fallback) {
      final raw = value[key];
      // Always opaque: a see-through background would show the desktop
      return raw is int ? Color(raw | 0xFF000000) : fallback;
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
      mainColor: color('mainColor', defaults.mainColor),
      secondColor: color('secondColor', defaults.secondColor),
      backgroundColor: color('backgroundColor', defaults.backgroundColor),
      glow: number('glow', defaults.glow, 0, 1.5),
      followSong: value['followSong'] is bool
          ? value['followSong'] as bool
          : defaults.followSong,
      legacyUi: value['legacyUi'] is bool
          ? value['legacyUi'] as bool
          : defaults.legacyUi,
    );
  }
}

class AppearanceController extends StateNotifier<AppearanceSettings> {
  AppearanceController(this._ref)
    : super(_preloaded ?? AppearanceSettings.defaults) {
    KazuroPalette.apply(state.palette);
    _load();
  }

  @override
  set state(AppearanceSettings value) {
    KazuroPalette.apply(value.palette);
    super.state = value;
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
      KazuroPalette.apply(saved.palette);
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
