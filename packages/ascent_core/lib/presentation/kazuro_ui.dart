// Kazuro's visual language, shared by both apps: the logo, the aurora behind
// the app, glass cards and the pill tabs.
//
// No live blur (BackdropFilter) and no endless animations: both are heavy on
// some GPUs. "Glass" is a translucent white layer with a hairline border, over
// an aurora drawn with plain radial gradients.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/appearance_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/core/theme/dynamic_theme_provider.dart';
import 'package:ascent_core/core/theme/kazuro_palette.dart';

// -----------------------------------------------------------------------------
// Logo

/// The Kazuro mark: a "K" whose arms are sound bars, on the aurora squircle.
class KazuroLogo extends StatelessWidget {
  final double size;

  /// Draw only the white "K" (no squircle), e.g. on a coloured surface.
  final bool glyphOnly;

  const KazuroLogo({super.key, this.size = 28, this.glyphOnly = false});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Kazuro',
      image: true,
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: _LogoPainter(glyphOnly: glyphOnly)),
      ),
    );
  }
}

class _LogoPainter extends CustomPainter {
  final bool glyphOnly;

  _LogoPainter({required this.glyphOnly});

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    if (!glyphOnly) {
      final rect = Offset.zero & size;
      final squircle = RRect.fromRectAndRadius(rect, Radius.circular(w * 0.3));
      canvas.save();
      canvas.clipRRect(squircle);
      canvas.drawRect(rect, Paint()..color = const Color(0xFF0E0A1C));
      void blob(double x, double y, double r, Color c) {
        final center = Offset(x * w, y * w);
        canvas.drawCircle(
          center,
          r * w,
          Paint()
            ..shader = RadialGradient(colors: [c, c.withOpacity(0)])
                .createShader(Rect.fromCircle(center: center, radius: r * w)),
        );
      }

      blob(0.15, 0.1, 1.0, AppConstants.brandViolet);
      blob(0.95, 0.25, 0.85, AppConstants.brandPink);
      blob(0.9, 1.0, 0.9, AppConstants.brandOrange);
      blob(0.0, 1.0, 0.75, AppConstants.brandBlue);
      canvas.restore();
    }
    // The "K": a stem and five pairs of bars spreading out like a sound wave
    final u = w / 100 * (glyphOnly ? 1.6 : 1.0);
    final cx = w / 2;
    final cy = w / 2;
    final paint = Paint()..color = Colors.white;
    final h = 58 * u;
    final sw = 10 * u;
    final left = cx - 28.2 * u;
    canvas.drawRRect(
      RRect.fromLTRBR(
        left,
        cy - h / 2,
        left + sw,
        cy + h / 2,
        Radius.circular(sw / 2),
      ),
      paint,
    );
    const n = 5;
    final bw = 6.4 * u;
    final gap = 2.9 * u;
    final bh = 13 * u;
    final slope = (h / 2 - bh / 2) / (n * (bw + gap));
    var x = left + sw + gap;
    for (var i = 0; i < n; i++) {
      final dy = (x + bw / 2 - (left + sw)) * slope;
      final barH = i == 0 ? bh * 1.35 : bh;
      for (final sign in const [-1, 1]) {
        final yc = cy + sign * dy;
        canvas.drawRRect(
          RRect.fromLTRBR(
            x,
            yc - barH / 2,
            x + bw,
            yc + barH / 2,
            Radius.circular(bw / 2),
          ),
          paint,
        );
      }
      x += bw + gap;
    }
  }

  @override
  bool shouldRepaint(_LogoPainter oldDelegate) =>
      oldDelegate.glyphOnly != glyphOnly;
}

/// The logo with "kazuro" next to it.
class KazuroWordmark extends StatelessWidget {
  final double size;

  const KazuroWordmark({super.key, this.size = 26});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        KazuroLogo(size: size),
        SizedBox(width: size * 0.38),
        Text(
          'kazuro',
          style: TextStyle(
            fontSize: size * 0.72,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.6,
            height: 1,
            color: AppConstants.textPrimary,
          ),
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// Aurora

/// Soft glows in the palette's colours (or the playing song's, if Settings
/// says so) over the background, drawn as radial gradients.
class Aurora extends ConsumerWidget {
  /// 0..1: how strong the glows are.
  final double intensity;

  const Aurora({super.key, this.intensity = 1});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(appearanceSettingsProvider);
    final strength =
        intensity * appearance.glow * (appearance.isFrosted ? 1.0 : 0.7);
    final palette = KazuroPalette.current;
    var a = palette.main;
    var b = palette.second;
    var c = palette.deep;
    if (appearance.followSong) {
      // The playing song's cover colours, when Settings asks for them
      final theme = ref.watch(dynamicThemeProvider);
      if (theme.isExtracted) {
        a = _vivid(theme.dominantColor);
        b = _vivid(theme.vibrantColor);
        c = Color.lerp(a, b, 0.5)!;
      }
    }
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _AuroraPainter(a: a, b: b, c: c, strength: strength),
        ),
      ),
    );
  }

  /// Bright enough to glow, never neon.
  static Color _vivid(Color color) {
    final hsl = HSLColor.fromColor(color);
    return hsl
        .withSaturation(hsl.saturation.clamp(0.35, 0.85))
        .withLightness(hsl.lightness.clamp(0.42, 0.6))
        .toColor();
  }
}

class _AuroraPainter extends CustomPainter {
  final Color a;
  final Color b;
  final Color c;
  final double strength;

  _AuroraPainter({
    required this.a,
    required this.b,
    required this.c,
    required this.strength,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = AppConstants.background);
    final span = size.longestSide;
    void glow(Offset center, double radius, Color color, double opacity) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              color.withOpacity((opacity * strength).clamp(0, 1)),
              color.withOpacity((opacity * strength * 0.35).clamp(0, 1)),
              color.withOpacity(0),
            ],
            stops: const [0, 0.45, 1],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }

    glow(Offset(size.width * 0.12, -span * 0.1), span * 0.62, a, 0.42);
    glow(Offset(size.width * 0.92, size.height * 0.05), span * 0.48, b, 0.3);
    glow(Offset(size.width * 0.7, size.height * 1.08), span * 0.55, c, 0.22);
    // A dark veil over the lower half keeps long lists calm and readable
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.transparent,
            AppConstants.background.withOpacity(0.55),
          ],
          stops: const [0.25, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_AuroraPainter old) =>
      old.a != a || old.b != b || old.c != c || old.strength != strength;
}

// -----------------------------------------------------------------------------
// Glass

/// A translucent card with a hairline border and a soft top highlight.
class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? color;
  final bool strong;

  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.radius = AppConstants.radiusPanel,
    this.color,
    this.strong = false,
  });

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: glassDecoration(
        radius: radius,
        color:
            color ?? (strong ? AppConstants.glassStrong : AppConstants.glass),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

/// The glass look as a decoration, for widgets that animate their own box.
BoxDecoration glassDecoration({
  double radius = AppConstants.radiusPanel,
  Color color = AppConstants.glass,
  bool highlighted = false,
}) {
  return BoxDecoration(
    borderRadius: BorderRadius.circular(radius),
    color: color,
    border: Border.all(
      color: highlighted
          ? AppConstants.glassHighlight
          : AppConstants.glassBorder,
    ),
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color.alphaBlend(Colors.white.withOpacity(0.035), color), color],
    ),
  );
}

/// A floating bar (player, menus): darker glass with a deep shadow, readable
/// over any content scrolling beneath it.
BoxDecoration floatingDecoration({double radius = AppConstants.radiusPanel}) {
  return BoxDecoration(
    borderRadius: BorderRadius.circular(radius),
    color: AppConstants.glassPanel,
    border: Border.all(color: AppConstants.glassBorder),
    boxShadow: const [
      BoxShadow(
        color: Color(0x66000000),
        blurRadius: 40,
        offset: Offset(0, 16),
      ),
      BoxShadow(color: Color(0x33000000), blurRadius: 8, offset: Offset(0, 2)),
    ],
  );
}

// -----------------------------------------------------------------------------
// Pill tabs

/// One choice in a [PillTabs] row.
class PillTab<T> {
  final T value;
  final String label;
  final IconData? icon;

  const PillTab(this.value, this.label, {this.icon});
}

/// A row of pill-shaped tabs; the selected one is a solid white pill.
class PillTabs<T> extends StatelessWidget {
  final List<PillTab<T>> tabs;
  final T? selected;
  final ValueChanged<T> onSelect;
  final bool compact;

  /// Show only the icons (the names become tooltips), for narrow windows.
  final bool iconsOnly;

  const PillTabs({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelect,
    this.compact = false,
    this.iconsOnly = false,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 8,
      children: [
        for (final tab in tabs)
          _PillTabButton(
            label: tab.label,
            icon: tab.icon,
            selected: tab.value == selected,
            compact: compact,
            iconOnly: iconsOnly && tab.icon != null,
            onTap: () => onSelect(tab.value),
          ),
      ],
    );
  }
}

class _PillTabButton extends StatefulWidget {
  final String label;
  final IconData? icon;
  final bool selected;
  final bool compact;
  final bool iconOnly;
  final VoidCallback onTap;

  const _PillTabButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.compact,
    required this.iconOnly,
    required this.onTap,
  });

  @override
  State<_PillTabButton> createState() => _PillTabButtonState();
}

class _PillTabButtonState extends State<_PillTabButton> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    final fg = selected ? const Color(0xFF0B0912) : AppConstants.textPrimary;
    return Semantics(
      button: true,
      selected: selected,
      label: widget.label,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (v) => setState(() => _hovered = v),
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap();
              return null;
            },
          ),
        },
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            height: widget.compact ? 32 : 38,
            padding: EdgeInsets.symmetric(horizontal: widget.compact ? 14 : 18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              color: selected
                  ? AppConstants.textPrimary
                  : (_hovered ? AppConstants.glassStrong : AppConstants.glass),
              border: Border.all(
                color: _focused
                    ? AppConstants.textPrimary
                    : (selected
                          ? Colors.transparent
                          : AppConstants.glassBorder),
                width: _focused ? 2 : 1,
              ),
            ),
            child: widget.iconOnly
                ? Tooltip(
                    message: widget.label,
                    child: Icon(widget.icon, size: 16, color: fg),
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (widget.icon != null) ...[
                        Icon(widget.icon, size: 15, color: fg),
                        const SizedBox(width: 7),
                      ],
                      Text(
                        widget.label,
                        style: TextStyle(
                          fontSize: widget.compact
                              ? AppFont.caption
                              : AppFont.body,
                          fontWeight: FontWeight.w600,
                          color: fg,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// A big greeting for the time of day.
String greetingFor(DateTime now) {
  final h = now.hour;
  if (h < 5) return 'Good night';
  if (h < 12) return 'Good morning';
  if (h < 18) return 'Good afternoon';
  return 'Good evening';
}

// -----------------------------------------------------------------------------
// Theme

/// Kazuro's look for Material's own controls (switches, sliders, menus,
/// tooltips, dialogs, snack bars), on top of an app's base theme.
ThemeData applyKazuroTheme(ThemeData base) {
  const menuShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.all(Radius.circular(16)),
    side: BorderSide(color: AppConstants.glassBorder),
  );
  return base.copyWith(
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? AppConstants.background
            : AppConstants.textSecondary,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? AppConstants.textPrimary
            : AppConstants.glassStrong,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? Colors.transparent
            : AppConstants.glassBorder,
      ),
    ),
    sliderTheme: base.sliderTheme.copyWith(
      activeTrackColor: AppConstants.textPrimary,
      inactiveTrackColor: AppConstants.glassStrong,
      thumbColor: AppConstants.textPrimary,
      overlayColor: Colors.white.withOpacity(0.08),
      trackHeight: 4,
    ),
    popupMenuTheme: base.popupMenuTheme.copyWith(
      color: AppConstants.popoverRaised,
      surfaceTintColor: Colors.transparent,
      shape: menuShape,
      elevation: 12,
      shadowColor: Colors.black,
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(AppConstants.popoverRaised),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        shape: const WidgetStatePropertyAll(menuShape),
      ),
    ),
    tooltipTheme: base.tooltipTheme.copyWith(
      decoration: BoxDecoration(
        color: AppConstants.popoverRaised,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppConstants.glassBorder),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    ),
    dialogTheme: base.dialogTheme.copyWith(
      backgroundColor: AppConstants.popover,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppConstants.radiusPanel),
        side: const BorderSide(color: AppConstants.glassBorder),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: AppConstants.popoverRaised,
      behavior: SnackBarBehavior.floating,
      contentTextStyle: const TextStyle(
        color: AppConstants.textPrimary,
        fontSize: AppFont.body,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppConstants.glassBorder),
      ),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: AppConstants.textPrimary,
    ),
    dividerTheme: const DividerThemeData(color: AppConstants.glassBorder),
  );
}

// -----------------------------------------------------------------------------
// Explore

/// Moods and genres on the Explore tab. Tapping one searches for its name.
const _genreNames = <(String, IconData)>[
  ('Chill', LucideIcons.cloudSun),
  ('Workout', LucideIcons.dumbbell),
  ('Focus', LucideIcons.brain),
  ('Party', LucideIcons.partyPopper),
  ('Hip hop', LucideIcons.mic),
  ('Pop', LucideIcons.sparkles),
  ('Rock', LucideIcons.guitar),
  ('Electronic', LucideIcons.audioWaveform),
  ('R&B', LucideIcons.heart),
  ('Jazz', LucideIcons.music2),
  ('Indie', LucideIcons.leaf),
  ('Lo-fi', LucideIcons.moon),
];

/// Moods and genres on the Explore tab: name, gradient and icon. The
/// gradients are shades of the palette chosen in Settings.
List<(String, Color, Color, IconData)> get exploreGenres {
  final palette = KazuroPalette.current;
  return [
    for (final (index, (name, icon)) in _genreNames.indexed)
      (
        name,
        Color.lerp(palette.main, palette.second, (index % 4) / 3)!,
        index.isEven ? palette.deep : palette.night,
        icon,
      ),
  ];
}

/// A gradient tile for one of [exploreGenres].
class GenreTile extends StatefulWidget {
  final (String, Color, Color, IconData) genre;
  final VoidCallback onTap;
  final double height;

  const GenreTile({
    super.key,
    required this.genre,
    required this.onTap,
    this.height = 96,
  });

  @override
  State<GenreTile> createState() => _GenreTileState();
}

class _GenreTileState extends State<GenreTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final (name, from, to, icon) = widget.genre;
    return Semantics(
      button: true,
      label: name,
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            height: widget.height,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AppConstants.radiusCard),
              border: Border.all(
                color: _hovered
                    ? AppConstants.glassHighlight
                    : Colors.transparent,
              ),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [from, to],
              ),
            ),
            child: Stack(
              children: [
                Positioned(
                  right: -10,
                  bottom: -14,
                  child: Transform.rotate(
                    angle: 0.3,
                    child: Icon(
                      icon,
                      size: widget.height * 0.75,
                      color: Colors.white.withOpacity(0.28),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    name,
                    style: const TextStyle(
                      fontSize: AppFont.title + 2,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
