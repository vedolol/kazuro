import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/appearance_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/core/theme/dynamic_theme_provider.dart';
import 'package:ascent_core/domain/models/music_track.dart';

String formatDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$s' : '${d.inMinutes}:$s';
}

/// A collection's total length: "1 h 12 min", "38 min"; empty when unknown.
String formatLength(Duration d) {
  final minutes = d.inMinutes;
  if (minutes <= 0) return '';
  return minutes >= 60
      ? '${minutes ~/ 60} h ${minutes % 60} min'
      : '$minutes min';
}

/// How long [tracks] play for in total.
Duration totalDuration(Iterable<MusicTrack> tracks) =>
    tracks.fold(Duration.zero, (sum, track) => sum + track.duration);

/// "1 song", "12 songs".
String songCount(int n) => '$n ${n == 1 ? 'song' : 'songs'}';

/// YouTube's standard thumbnails are 4:3 with black bars around 16:9
/// content; zooming by 4/3 when cropping to a square removes the bars.
bool isLetterboxedThumbnail(String url) =>
    (url.contains('ytimg.com') || url.contains('img.youtube.com')) &&
    !url.contains('maxresdefault');

/// [c] made deep and calm enough to sit behind white text.
Color toneDown(Color c) {
  final hsl = HSLColor.fromColor(c);
  return hsl
      .withLightness(hsl.lightness.clamp(0.16, 0.3))
      .withSaturation(hsl.saturation.clamp(0.0, 0.65))
      .toColor();
}

/// The interface-spacing scale from the appearance settings, available to
/// every custom widget below the app root.
class AppDensity extends InheritedWidget {
  final double scale;

  const AppDensity({super.key, required this.scale, required super.child});

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppDensity>()?.scale ?? 1;

  @override
  bool updateShouldNotify(AppDensity oldWidget) => scale != oldWidget.scale;
}

extension AppDensityContext on BuildContext {
  double get uiScale => AppDensity.of(this);
}

/// Rounded album artwork with a neutral placeholder.
class Artwork extends ConsumerWidget {
  final String? url;
  final double size;
  final double radius;

  const Artwork({
    super.key,
    required this.url,
    required this.size,
    this.radius = 6,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(appearanceSettingsProvider);
    final effectiveRadius = radius == 0
        ? 0.0
        : appearance.artworkRadius * radius / 6;
    final placeholder = Container(
      color: AppConstants.surfaceRaised,
      alignment: Alignment.center,
      child: Icon(
        LucideIcons.music,
        size: size * 0.32,
        color: AppConstants.textTertiary,
      ),
    );
    final source = url;
    Widget image = placeholder;
    if (source != null && source.isNotEmpty) {
      if (source.startsWith('data:image')) {
        final comma = source.indexOf(',');
        try {
          image = Image.memory(
            base64Decode(source.substring(comma + 1)),
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => placeholder,
          );
        } catch (_) {
          image = placeholder;
        }
      } else if (!source.startsWith('http') && File(source).existsSync()) {
        image = Image.file(
          File(source),
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => placeholder,
        );
      } else {
        image = Transform.scale(
          scale: isLetterboxedThumbnail(source) ? 4 / 3 : 1,
          child: CachedNetworkImage(
            imageUrl: source,
            fit: BoxFit.cover,
            placeholder: (_, _) => placeholder,
            errorWidget: (_, _, _) => placeholder,
          ),
        );
      }
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(effectiveRadius),
      child: SizedBox(width: size, height: size, child: image),
    );
  }
}

/// A cover for collections without a picture (Liked songs, Local files…):
/// a gradient of [color] with [icon] on it.
class IconCover extends ConsumerWidget {
  final IconData icon;
  final Color color;
  final double size;
  final double radius;

  const IconCover({
    super.key,
    required this.icon,
    required this.color,
    required this.size,
    this.radius = 6,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(appearanceSettingsProvider);
    final effectiveRadius = radius == 0
        ? 0.0
        : appearance.artworkRadius * radius / 6;
    final hsl = HSLColor.fromColor(color);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(effectiveRadius),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            hsl.withLightness(hsl.lightness.clamp(0.45, 0.6)).toColor(),
            hsl.withLightness(0.2).withHue((hsl.hue + 30) % 360).toColor(),
          ],
        ),
      ),
      child: Icon(icon, size: size * 0.38, color: Colors.white, fill: 1),
    );
  }
}

/// Opaque by default; when Frosted glass is selected it becomes translucent
/// and blurs content behind it using the user's live appearance values.
class AppearanceSurface extends ConsumerWidget {
  final Widget child;
  final Color color;
  final double radiusScale;
  final Border? border;

  /// How strongly this surface follows the global glass opacity. Larger
  /// panels use less so the app doesn't become opaque twice over.
  final double opacityScale;

  /// Whether this surface also blurs what is behind it. The large shell
  /// panels skip the extra filter because the colour wash behind them is
  /// already smooth.
  final bool blurEnabled;

  const AppearanceSurface({
    super.key,
    required this.child,
    this.color = AppConstants.surfaceRaised,
    this.radiusScale = 1,
    this.border,
    this.opacityScale = 1,
    this.blurEnabled = true,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(appearanceSettingsProvider);
    final radius = BorderRadius.circular(appearance.radius(radiusScale));
    final decoration = BoxDecoration(
      color: appearance.isFrosted
          ? color.withOpacity(
              (appearance.surfaceOpacity * opacityScale).clamp(0.0, 1.0),
            )
          : color,
      borderRadius: radius,
      border: border,
    );
    Widget surface = DecoratedBox(decoration: decoration, child: child);
    if (appearance.isFrosted && blurEnabled && appearance.blur > 0) {
      surface = BackdropFilter(
        filter: ui.ImageFilter.blur(
          sigmaX: appearance.blur,
          sigmaY: appearance.blur,
        ),
        child: surface,
      );
    }
    return ClipRRect(borderRadius: radius, child: surface);
  }
}

/// A dialog that follows the appearance settings the same way the settings
/// window does: frosted glass with a live blur, or a solid panel.
class AppearanceDialog extends ConsumerWidget {
  final Widget child;
  final double radiusScale;

  const AppearanceDialog({
    super.key,
    required this.child,
    this.radiusScale = 1,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(appearanceSettingsProvider);
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(30),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(appearance.radius(radiusScale)),
        side: const BorderSide(color: AppConstants.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: AppearanceSurface(
        color: AppConstants.surfaceRaised,
        radiusScale: radiusScale,
        border: Border.all(color: AppConstants.border),
        child: child,
      ),
    );
  }
}

/// The shared app canvas. It follows the current cover's colour palette with
/// an animated gradient; the artwork itself is never drawn here. Frosted
/// surfaces blur this colour wash, which keeps the glass feeling tied to the
/// music without showing a giant blurred cover behind the UI.
class AppearanceBackdrop extends ConsumerWidget {
  final Widget child;

  const AppearanceBackdrop({super.key, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(appearanceSettingsProvider);
    final theme = ref.watch(dynamicThemeProvider);
    final content = AppDensity(scale: appearance.spacing, child: child);

    if (!appearance.isFrosted) {
      // Even the solid theme keeps a quiet tint of the current cover, so the
      // app still follows the music instead of staying flat grey.
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.alphaBlend(
                toneDown(theme.dominantColor).withOpacity(0.32),
                AppConstants.background,
              ),
              Color.alphaBlend(
                toneDown(theme.vibrantColor).withOpacity(0.14),
                AppConstants.background,
              ),
              AppConstants.background,
            ],
            stops: const [0, 0.45, 1],
          ),
        ),
        child: content,
      );
    }
    // The dynamic theme already eases between cover colours, so this plain
    // gradient animates with the music. The glass blur slider softens it on
    // panels while these colours show through the gaps.
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(
              toneDown(theme.dominantColor).withOpacity(0.9),
              AppConstants.background,
            ),
            Color.alphaBlend(
              toneDown(theme.vibrantColor).withOpacity(0.55),
              AppConstants.background,
            ),
            AppConstants.background,
          ],
          stops: const [0, 0.45, 1],
        ),
      ),
      child: content,
    );
  }
}

/// A wash of [color] fading down into the page, behind a header.
class HeroBackdrop extends StatelessWidget {
  final Color? color;
  final Widget child;

  const HeroBackdrop({super.key, required this.color, required this.child});

  @override
  Widget build(BuildContext context) {
    final target = color == null ? Colors.transparent : toneDown(color!);
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: target),
      duration: const Duration(milliseconds: 500),
      builder: (context, tone, child) => DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              (tone ?? target).withOpacity((tone ?? target).opacity * 0.9),
              (tone ?? target).withOpacity(0),
            ],
          ),
        ),
        child: child,
      ),
      child: child,
    );
  }
}

/// A clickable area for the app's own buttons: hover feedback, Tab focus
/// with a visible ring, Enter to press, and a label for screen readers.
class Pressable extends StatefulWidget {
  final Widget Function(BuildContext context, bool hovered) builder;
  final VoidCallback? onPressed;
  final ValueChanged<Offset>? onSecondaryTap;
  final ValueChanged<bool>? onHover;
  final String? label;
  final BorderRadius radius;

  const Pressable({
    super.key,
    required this.builder,
    required this.onPressed,
    this.onSecondaryTap,
    this.onHover,
    this.label,
    this.radius = const BorderRadius.all(Radius.circular(8)),
  });

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    return FocusableActionDetector(
      enabled: enabled,
      mouseCursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onShowHoverHighlight: (hovered) {
        setState(() => _hovered = hovered);
        widget.onHover?.call(hovered);
      },
      onShowFocusHighlight: (focused) => setState(() => _focused = focused),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onPressed?.call();
            return null;
          },
        ),
      },
      child: Semantics(
        button: true,
        enabled: enabled,
        label: widget.label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onPressed,
          onSecondaryTapUp: widget.onSecondaryTap == null
              ? null
              : (d) => widget.onSecondaryTap!(d.globalPosition),
          child: Container(
            foregroundDecoration: _focused
                ? BoxDecoration(
                    borderRadius: widget.radius,
                    border: Border.all(
                      color: AppConstants.textPrimary.withOpacity(0.85),
                      width: 2,
                    ),
                  )
                : null,
            child: widget.builder(context, _hovered),
          ),
        ),
      ),
    );
  }
}

/// Icon button that brightens on hover; no splash, no background.
class IconAction extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final double size;
  final Color? color;
  final bool active;
  final Color activeColor;

  const IconAction({
    super.key,
    required this.icon,
    this.onPressed,
    this.tooltip,
    this.size = 18,
    this.color,
    this.active = false,
    this.activeColor = AppConstants.textPrimary,
  });

  @override
  Widget build(BuildContext context) {
    Widget child = Pressable(
      onPressed: onPressed,
      label: tooltip,
      radius: BorderRadius.circular(size),
      builder: (context, hovered) => Padding(
        padding: const EdgeInsets.all(8),
        child: Icon(
          icon,
          size: size,
          color:
              color ??
              (active
                  ? activeColor
                  : (hovered
                        ? AppConstants.textPrimary
                        : AppConstants.textSecondary)),
        ),
      ),
    );
    if (tooltip != null) {
      child = Tooltip(
        message: tooltip!,
        excludeFromSemantics: true,
        waitDuration: const Duration(milliseconds: 600),
        child: child,
      );
    }
    return child;
  }
}

/// Solid circular play/pause button.
class PlayButton extends StatelessWidget {
  final bool isPlaying;
  final bool isLoading;
  final VoidCallback onPressed;
  final double size;
  final Color color;

  const PlayButton({
    super.key,
    required this.isPlaying,
    required this.onPressed,
    this.isLoading = false,
    this.size = 40,
    this.color = AppConstants.textPrimary,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onPressed: onPressed,
      label: isPlaying ? 'Pause' : 'Play',
      radius: BorderRadius.circular(size),
      builder: (context, hovered) => AnimatedScale(
        scale: hovered ? 1.05 : 1,
        duration: const Duration(milliseconds: 120),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          width: size,
          height: size,
          decoration: BoxDecoration(shape: BoxShape.circle, color: color),
          alignment: Alignment.center,
          child: isLoading
              ? SizedBox(
                  width: size * 0.4,
                  height: size * 0.4,
                  child: const CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppConstants.background,
                  ),
                )
              : Padding(
                  padding: EdgeInsets.only(left: isPlaying ? 0 : size * 0.04),
                  child: Icon(
                    isPlaying ? LucideIcons.pause : LucideIcons.play,
                    size: size * 0.42,
                    color: AppConstants.background,
                    fill: 1,
                  ),
                ),
        ),
      ),
    );
  }
}

/// Thin seek bar that thickens and shows a thumb on hover.
class SeekBar extends StatefulWidget {
  final Duration position;
  final Duration duration;
  final Duration buffered;
  final Color color;
  final ValueChanged<Duration> onSeek;
  final bool showTimes;

  const SeekBar({
    super.key,
    required this.position,
    required this.duration,
    required this.onSeek,
    this.buffered = Duration.zero,
    this.color = AppConstants.textPrimary,
    this.showTimes = true,
  });

  @override
  State<SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<SeekBar> {
  bool _hovered = false;
  double? _dragRatio;

  double _ratioOf(Duration d) {
    final total = widget.duration.inMilliseconds;
    if (total <= 0) return 0;
    return (d.inMilliseconds / total).clamp(0.0, 1.0);
  }

  Duration _durationOf(double ratio) =>
      Duration(milliseconds: (ratio * widget.duration.inMilliseconds).round());

  @override
  Widget build(BuildContext context) {
    final progress = _dragRatio ?? _ratioOf(widget.position);
    final active = _hovered || _dragRatio != null;
    const timeStyle = TextStyle(
      fontSize: AppFont.micro,
      color: AppConstants.textTertiary,
      fontFeatures: [FontFeature.tabularFigures()],
    );

    final bar = LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        double ratioAt(double dx) => (dx / width).clamp(0.0, 1.0);
        return MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (d) =>
                setState(() => _dragRatio = ratioAt(d.localPosition.dx)),
            onHorizontalDragUpdate: (d) =>
                setState(() => _dragRatio = ratioAt(d.localPosition.dx)),
            onHorizontalDragEnd: (_) {
              if (_dragRatio != null) widget.onSeek(_durationOf(_dragRatio!));
              setState(() => _dragRatio = null);
            },
            onTapUp: (d) =>
                widget.onSeek(_durationOf(ratioAt(d.localPosition.dx))),
            child: SizedBox(
              // Phones need room for a finger
              height: Platform.isAndroid ? 28 : 16,
              child: Stack(
                alignment: Alignment.centerLeft,
                clipBehavior: Clip.none,
                children: [
                  _track(width, 1.0, Colors.white.withOpacity(0.12), active),
                  _track(
                    width,
                    _ratioOf(widget.buffered),
                    Colors.white.withOpacity(0.10),
                    active,
                  ),
                  _track(
                    width,
                    progress,
                    active ? widget.color : widget.color.withOpacity(0.9),
                    active,
                  ),
                  if (active)
                    Positioned(
                      left: (progress * width - 6).clamp(-6.0, width - 6),
                      child: Container(
                        width: 12,
                        height: 12,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppConstants.textPrimary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );

    if (!widget.showTimes) return bar;
    return Row(
      children: [
        SizedBox(
          width: 40,
          child: Text(
            formatDuration(
              _dragRatio != null ? _durationOf(_dragRatio!) : widget.position,
            ),
            textAlign: TextAlign.right,
            style: timeStyle,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(child: bar),
        const SizedBox(width: 10),
        SizedBox(
          width: 40,
          child: Text(formatDuration(widget.duration), style: timeStyle),
        ),
      ],
    );
  }

  Widget _track(double width, double ratio, Color color, bool active) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      width: width * ratio,
      height: active ? 5 : 3,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(3),
      ),
    );
  }
}

/// Large page title used at the top of each view.
class PageHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget? leading;

  const PageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.leading,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 28, 32, 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 20)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.pageTitle,
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(subtitle!, style: AppText.meta),
                ],
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

/// Small pill button for page actions ("Play", "Import files").
class PillButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback onPressed;
  final bool primary;
  final Color color;

  const PillButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.primary = false,
    this.color = AppConstants.textPrimary,
  });

  @override
  Widget build(BuildContext context) {
    final fg = primary ? AppConstants.background : AppConstants.textPrimary;
    return Pressable(
      onPressed: onPressed,
      label: label,
      radius: BorderRadius.circular(18),
      builder: (context, hovered) => AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: primary
              ? (hovered ? color.withOpacity(0.88) : color)
              : (hovered
                    ? Colors.white.withOpacity(0.10)
                    : Colors.white.withOpacity(0.06)),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 15, color: fg),
              const SizedBox(width: 8),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: AppFont.caption,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Centered icon + message for empty states.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;

  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.05),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 28, color: AppConstants.textSecondary),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: AppFont.bodyLarge,
                fontWeight: FontWeight.w600,
                color: AppConstants.textPrimary,
              ),
            ),
            if (message != null) ...[
              const SizedBox(height: 6),
              Text(message!, textAlign: TextAlign.center, style: AppText.meta),
            ],
          ],
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Loading placeholders

/// Fades its child in and out gently while something loads.
class SkeletonPulse extends StatefulWidget {
  final Widget child;

  const SkeletonPulse({super.key, required this.child});

  @override
  State<SkeletonPulse> createState() => _SkeletonPulseState();
}

class _SkeletonPulseState extends State<SkeletonPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Opacity only: the content is drawn once and just faded
    return FadeTransition(
      opacity: Tween(
        begin: 0.45,
        end: 1.0,
      ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut)),
      child: RepaintBoundary(child: widget.child),
    );
  }
}

/// A gray block standing in for content that's loading.
class SkeletonBox extends StatelessWidget {
  final double? width;
  final double height;
  final double radius;
  final bool circle;

  const SkeletonBox({
    super.key,
    this.width,
    required this.height,
    this.radius = 4,
    this.circle = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: AppConstants.surfaceRaised,
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circle ? null : BorderRadius.circular(radius),
      ),
    );
  }
}

/// Placeholder for a cover card: a square and two lines.
class SkeletonCard extends StatelessWidget {
  final double size;
  final bool circle;

  const SkeletonCard({super.key, required this.size, this.circle = false});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      child: Column(
        crossAxisAlignment: circle
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: [
          SkeletonBox(width: size, height: size, radius: 6, circle: circle),
          const SizedBox(height: 10),
          SkeletonBox(width: size * 0.8, height: 11),
          const SizedBox(height: 6),
          SkeletonBox(width: size * 0.5, height: 9),
        ],
      ),
    );
  }
}

/// Placeholder for a song row: artwork and two lines.
class SkeletonRow extends StatelessWidget {
  final double artSize;
  final EdgeInsetsGeometry padding;

  const SkeletonRow({
    super.key,
    this.artSize = 44,
    this.padding = const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Row(
        children: [
          SkeletonBox(width: artSize, height: artSize, radius: 5),
          const SizedBox(width: 14),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBox(width: box.maxWidth * 0.55, height: 12),
                  const SizedBox(height: 7),
                  SkeletonBox(width: box.maxWidth * 0.32, height: 10),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A column of [count] placeholder song rows.
class SkeletonRows extends StatelessWidget {
  final int count;
  final double artSize;
  final EdgeInsetsGeometry padding;

  const SkeletonRows({
    super.key,
    this.count = 8,
    this.artSize = 44,
    this.padding = const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
  });

  @override
  Widget build(BuildContext context) {
    return SkeletonPulse(
      child: Column(
        children: [
          for (var i = 0; i < count; i++)
            SkeletonRow(artSize: artSize, padding: padding),
        ],
      ),
    );
  }
}

/// Placeholder for a horizontal shelf of cover cards.
class SkeletonShelf extends StatelessWidget {
  final double cardSize;
  final double spacing;
  final EdgeInsetsGeometry padding;
  final bool circle;

  const SkeletonShelf({
    super.key,
    required this.cardSize,
    this.spacing = 12,
    this.padding = const EdgeInsets.symmetric(horizontal: 20),
    this.circle = false,
  });

  @override
  Widget build(BuildContext context) {
    return SkeletonPulse(
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const NeverScrollableScrollPhysics(),
        padding: padding,
        itemCount: 8,
        separatorBuilder: (_, _) => SizedBox(width: spacing),
        itemBuilder: (_, _) => SkeletonCard(size: cardSize, circle: circle),
      ),
    );
  }
}

/// Placeholder for a block of text: [count] lines of varying length.
class SkeletonLines extends StatelessWidget {
  final int count;
  final double lineHeight;
  final double spacing;
  final EdgeInsetsGeometry padding;
  final CrossAxisAlignment alignment;

  const SkeletonLines({
    super.key,
    this.count = 5,
    this.lineHeight = 12,
    this.spacing = 12,
    this.padding = EdgeInsets.zero,
    this.alignment = CrossAxisAlignment.start,
  });

  static const _widths = [0.82, 0.6, 0.9, 0.48, 0.72, 0.66];

  @override
  Widget build(BuildContext context) {
    return SkeletonPulse(
      child: Padding(
        padding: padding,
        child: LayoutBuilder(
          builder: (context, box) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: alignment,
            children: [
              for (var i = 0; i < count; i++) ...[
                if (i > 0) SizedBox(height: spacing),
                SkeletonBox(
                  width: box.maxWidth * _widths[i % _widths.length],
                  height: lineHeight,
                  radius: lineHeight / 2,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Small animations

/// Gives [child] a little bounce whenever [liked] turns on.
class HeartPop extends StatefulWidget {
  final bool liked;
  final Widget child;

  const HeartPop({super.key, required this.liked, required this.child});

  @override
  State<HeartPop> createState() => _HeartPopState();
}

class _HeartPopState extends State<HeartPop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
  );
  late final Animation<double> _scale = TweenSequence([
    TweenSequenceItem(
      tween: Tween(
        begin: 1.0,
        end: 1.35,
      ).chain(CurveTween(curve: Curves.easeOut)),
      weight: 35,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: 1.35,
        end: 1.0,
      ).chain(CurveTween(curve: Curves.elasticOut)),
      weight: 65,
    ),
  ]).animate(_controller);

  @override
  void didUpdateWidget(HeartPop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.liked && !oldWidget.liked) _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ScaleTransition(scale: _scale, child: widget.child);
}

/// Three bouncing bars marking the song that's playing; still while paused.
///
/// Phones animate smoothly. On Windows the bars step a few times a second
/// instead, so a playing list doesn't redraw at the screen's refresh rate.
class PlayingBars extends StatefulWidget {
  final bool playing;
  final Color color;
  final double size;

  const PlayingBars({
    super.key,
    required this.playing,
    required this.color,
    this.size = 15,
  });

  @override
  State<PlayingBars> createState() => _PlayingBarsState();
}

class _PlayingBarsState extends State<PlayingBars>
    with SingleTickerProviderStateMixin {
  static final bool _smooth = Platform.isAndroid;
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );
  final _phase = ValueNotifier<double>(0);
  Timer? _stepper;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => _phase.value = _controller.value);
    _sync();
  }

  @override
  void didUpdateWidget(PlayingBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing != widget.playing) _sync();
  }

  void _sync() {
    if (!widget.playing) {
      _controller.stop();
      _stepper?.cancel();
      _stepper = null;
      return;
    }
    if (_smooth) {
      _controller.repeat();
    } else {
      _stepper ??= Timer.periodic(const Duration(milliseconds: 170), (_) {
        _phase.value = (_phase.value + 0.071) % 1;
      });
    }
  }

  @override
  void dispose() {
    _stepper?.cancel();
    _controller.dispose();
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: _BarsPainter(
          phase: _phase,
          playing: widget.playing,
          color: widget.color,
        ),
      ),
    );
  }
}

class _BarsPainter extends CustomPainter {
  final ValueNotifier<double> phase;
  final bool playing;
  final Color color;

  _BarsPainter({
    required this.phase,
    required this.playing,
    required this.color,
  }) : super(repaint: phase);

  static const _speeds = [3.0, 4.0, 5.0];
  static const _offsets = [0.0, 0.35, 0.7];
  static const _still = [0.45, 0.8, 0.6];

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final barWidth = size.width / 4.2;
    final gap = (size.width - barWidth * 3) / 2;
    for (var i = 0; i < 3; i++) {
      final level = playing
          ? 0.3 +
                0.7 *
                    (0.5 +
                        0.5 *
                            math.sin(
                              2 * math.pi * (phase.value * _speeds[i]) +
                                  _offsets[i] * 2 * math.pi,
                            ))
          : _still[i];
      final height = size.height * level;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            i * (barWidth + gap),
            size.height - height,
            barWidth,
            height,
          ),
          Radius.circular(barWidth / 2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) =>
      old.playing != playing || old.color != color;
}
