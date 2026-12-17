import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// The app's colours, chosen in Settings → Appearance. [AppConstants] reads
/// its background, surfaces and accents from here, so changing the palette
/// recolours the whole interface.
class KazuroPalette {
  /// The colour gradients, glows and highlights start from.
  final Color main;

  /// The colour gradients fade towards.
  final Color second;

  /// The page background behind everything.
  final Color background;

  const KazuroPalette({
    required this.main,
    required this.second,
    required this.background,
  });

  static const midnight = KazuroPalette(
    main: Color(0xFF2563EB),
    second: Color(0xFF0EA5E9),
    background: Color(0xFF030407),
  );

  /// Ready-made looks shown in Settings, the first one being the default.
  static const presets = <(String, KazuroPalette)>[
    ('Midnight', midnight),
    (
      'Violet',
      KazuroPalette(
        main: Color(0xFF7C3AED),
        second: Color(0xFFC084FC),
        background: Color(0xFF060409),
      ),
    ),
    (
      'Rose',
      KazuroPalette(
        main: Color(0xFFE11D48),
        second: Color(0xFFFB7185),
        background: Color(0xFF080405),
      ),
    ),
    (
      'Emerald',
      KazuroPalette(
        main: Color(0xFF059669),
        second: Color(0xFF34D399),
        background: Color(0xFF030705),
      ),
    ),
    (
      'Sunset',
      KazuroPalette(
        main: Color(0xFFEA580C),
        second: Color(0xFFF472B6),
        background: Color(0xFF080504),
      ),
    ),
    (
      'Aurora',
      KazuroPalette(
        main: Color(0xFF8B5CF6),
        second: Color(0xFFEC4899),
        background: Color(0xFF08070D),
      ),
    ),
    (
      'Ocean',
      KazuroPalette(
        main: Color(0xFF0891B2),
        second: Color(0xFF2DD4BF),
        background: Color(0xFF020607),
      ),
    ),
    (
      'Gold',
      KazuroPalette(
        main: Color(0xFFCA8A04),
        second: Color(0xFFFDE047),
        background: Color(0xFF070603),
      ),
    ),
    (
      'Mono',
      KazuroPalette(
        main: Color(0xFF52525B),
        second: Color(0xFFA1A1AA),
        background: Color(0xFF040404),
      ),
    ),
  ];

  static KazuroPalette _current = midnight;

  /// The palette the interface is drawn with right now.
  static KazuroPalette get current => _current;

  /// Switches the palette and redraws every widget, including ones built
  /// as `const`, which would otherwise keep their old colours.
  static void apply(KazuroPalette next) {
    if (next == _current) return;
    _current = next;
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      void mark(Element element) {
        element.markNeedsBuild();
        element.visitChildren(mark);
      }

      binding.rootElement?.visitChildren(mark);
    });
    if (binding.schedulerPhase == SchedulerPhase.idle) binding.scheduleFrame();
  }

  /// [main] darkened: deep tones for gradients' far ends.
  Color get deep => _shade(main, 0.32);

  /// Almost black, with a hint of [main].
  Color get night => _shade(main, 0.14);

  Color get surface =>
      Color.alphaBlend(main.withOpacity(0.03), _lift(background, 0.03));

  Color get surfaceRaised =>
      Color.alphaBlend(main.withOpacity(0.05), _lift(background, 0.06));

  static Color _shade(Color color, double lightness) {
    final hsl = HSLColor.fromColor(color);
    return hsl
        .withLightness(lightness)
        .withSaturation((hsl.saturation * 0.9).clamp(0, 1))
        .toColor();
  }

  static Color _lift(Color color, double amount) =>
      Color.alphaBlend(Colors.white.withOpacity(amount), color);

  @override
  bool operator ==(Object other) =>
      other is KazuroPalette &&
      other.main == main &&
      other.second == second &&
      other.background == background;

  @override
  int get hashCode => Object.hash(main, second, background);
}
