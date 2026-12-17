import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../application/appearance_controller.dart';
import '../application/audio_player_controller.dart';
import '../application/taste_lab.dart';
import '../core/constants/app_constants.dart';
import '../core/theme/dynamic_theme_provider.dart';
import '../domain/models/music_track.dart';
import 'ui.dart';

typedef TasteTrackBuilder =
    Widget Function(
      BuildContext context,
      MusicTrack track,
      List<MusicTrack> queue,
      int index,
    );

class TasteLabSurface extends ConsumerWidget {
  final TasteTrackBuilder trackBuilder;
  final EdgeInsets padding;

  const TasteLabSurface({
    super.key,
    required this.trackBuilder,
    this.padding = const EdgeInsets.fromLTRB(32, 28, 32, 120),
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracks = ref.watch(tasteLabTracksProvider);
    if (tracks.isEmpty) {
      return const EmptyState(
        icon: LucideIcons.sparkles,
        title: 'Taste Lab needs a signal',
        message: 'Like songs or build a playlist, then come back to shape a mix.',
      );
    }
    final anchors = ref.watch(tasteLabAnchorsProvider);
    final savedSelection = ref.watch(tasteLabSelectionProvider);
    final selected = effectiveTasteSelection(anchors, savedSelection);
    final adventure = ref.watch(tasteLabAdventureProvider);
    final recommendations = ref.watch(tasteLabRecommendationsProvider);
    final accent =
        ref.watch(dynamicThemeProvider.select((theme) => theme.accentColor)) ??
        AppConstants.defaultAccent;
    final reduceMotion = ref.watch(
      appearanceSettingsProvider.select((settings) => settings.reduceMotion),
    );

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            padding.left,
            padding.top,
            padding.right,
            0,
          ),
          sliver: SliverList.list(
            children: [
              const Text('Taste Lab', style: AppText.pageTitle),
              const SizedBox(height: 6),
              const Text(
                'Pull artists into your mix, then decide how far Ascent should wander.',
                style: AppText.meta,
              ),
              const SizedBox(height: 22),
              AppearanceSurface(
                color: AppConstants.surface,
                border: Border.all(color: AppConstants.border),
                blurEnabled: false,
                child: Column(
                  children: [
                    SizedBox(
                      height: 390,
                      child: _TasteField(
                        anchors: anchors,
                        selected: selected,
                        accent: accent,
                        reduceMotion: reduceMotion,
                        onToggle: (name) => _toggleAnchor(
                          ref,
                          anchors,
                          selected,
                          name,
                        ),
                      ),
                    ),
                    Container(height: 1, color: AppConstants.border),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(22, 18, 22, 20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const Text(
                                'Familiar',
                                style: TextStyle(
                                  fontSize: AppFont.caption,
                                  fontWeight: FontWeight.w600,
                                  color: AppConstants.textSecondary,
                                ),
                              ),
                              Expanded(
                                child: Slider(
                                  value: adventure,
                                  activeColor: accent,
                                  inactiveColor: Colors.white.withOpacity(0.1),
                                  onChanged: (value) => ref
                                      .read(tasteLabAdventureProvider.notifier)
                                      .state = value,
                                ),
                              ),
                              const Text(
                                'Uncharted',
                                style: TextStyle(
                                  fontSize: AppFont.caption,
                                  fontWeight: FontWeight.w600,
                                  color: AppConstants.textSecondary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          Text(
                            _adventureCopy(adventure),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: AppFont.small,
                              color: AppConstants.textTertiary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 30),
              _ResultsHeader(
                count: recommendations.valueOrNull?.length,
                accent: accent,
                onRefresh: () {
                  final round = ref.read(tasteLabRoundProvider.notifier);
                  round.state = round.state + 1;
                },
                onPlay: recommendations.valueOrNull?.isNotEmpty ?? false
                    ? () => ref
                          .read(audioPlayerProvider.notifier)
                          .playAll(
                            recommendations.value!,
                            source: 'taste-lab',
                          )
                    : null,
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
        recommendations.when(
          loading: () => SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: padding.left),
            sliver: const SliverToBoxAdapter(
              child: SkeletonPulse(
                child: Column(
                  children: [
                    SkeletonRow(),
                    SkeletonRow(),
                    SkeletonRow(),
                    SkeletonRow(),
                  ],
                ),
              ),
            ),
          ),
          error: (_, _) => const SliverToBoxAdapter(
            child: EmptyState(
              icon: LucideIcons.wifiOff,
              title: "Couldn't run the lab",
              message: 'Check your connection, then refresh the mix.',
            ),
          ),
          data: (results) => results.isEmpty
              ? const SliverToBoxAdapter(
                  child: EmptyState(
                    icon: LucideIcons.searchX,
                    title: 'No new matches yet',
                    message: 'Move an artist or change the adventure level.',
                  ),
                )
              : SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    padding.left,
                    0,
                    padding.right,
                    padding.bottom,
                  ),
                  sliver: SliverList.builder(
                    itemCount: results.length,
                    itemBuilder: (context, index) => trackBuilder(
                      context,
                      results[index],
                      results,
                      index,
                    ),
                  ),
                ),
        ),
      ],
    );
  }

  void _toggleAnchor(
    WidgetRef ref,
    List<TasteAnchor> anchors,
    Set<String> selected,
    String name,
  ) {
    final next = {...selected};
    if (next.contains(name)) {
      if (next.length == 1) return;
      next.remove(name);
    } else if (next.length < 5) {
      next.add(name);
    }
    ref.read(tasteLabSelectionProvider.notifier).state = next;
    ref.read(tasteLabRoundProvider.notifier).state = 0;
  }
}

class _TasteField extends StatelessWidget {
  final List<TasteAnchor> anchors;
  final Set<String> selected;
  final Color accent;
  final bool reduceMotion;
  final ValueChanged<String> onToggle;

  const _TasteField({
    required this.anchors,
    required this.selected,
    required this.accent,
    required this.reduceMotion,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 560;
        final shown = anchors.take(compact ? 8 : 10).toList();
        final center = Offset(constraints.maxWidth / 2, constraints.maxHeight / 2);
        final points = <Offset>[
          for (var i = 0; i < shown.length; i++)
            _pointFor(
              center,
              i,
              shown.length,
              selected.contains(shown[i].name),
              compact,
              constraints.maxWidth,
            ),
        ];
        final duration = reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 260);
        return Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _TasteFieldPainter(
                  center: center,
                  points: points,
                  active: [
                    for (final anchor in shown)
                      selected.contains(anchor.name),
                  ],
                  accent: accent,
                ),
              ),
            ),
            Positioned(
              left: center.dx - 58,
              top: center.dy - 58,
              width: 116,
              height: 116,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color.alphaBlend(
                    accent.withOpacity(0.18),
                    AppConstants.surfaceRaised,
                  ),
                  border: Border.all(color: accent.withOpacity(0.55)),
                  boxShadow: [
                    BoxShadow(
                      color: accent.withOpacity(0.16),
                      blurRadius: 28,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(LucideIcons.sparkles, color: accent, size: 25),
                    const SizedBox(height: 6),
                    Text(
                      '${selected.length} anchors',
                      style: const TextStyle(
                        fontSize: AppFont.caption,
                        fontWeight: FontWeight.w800,
                        color: AppConstants.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            for (var i = 0; i < shown.length; i++)
              AnimatedPositioned(
                duration: duration,
                curve: Curves.easeOutCubic,
                left: (points[i].dx - 48).clamp(
                  4.0,
                  constraints.maxWidth - 100,
                ).toDouble(),
                top: points[i].dy - 45,
                width: 96,
                height: 90,
                child: _AnchorNode(
                  anchor: shown[i],
                  selected: selected.contains(shown[i].name),
                  accent: accent,
                  duration: duration,
                  onPressed: () => onToggle(shown[i].name),
                ),
              ),
          ],
        );
      },
    );
  }
}

Offset _pointFor(
  Offset center,
  int index,
  int count,
  bool selected,
  bool compact,
  double width,
) {
  final angle = -math.pi / 2 + math.pi * 2 * index / count;
  final radiusX = selected
      ? math.min(width * 0.25, compact ? 100.0 : 150.0)
      : math.min(width * 0.43, compact ? 155.0 : 270.0);
  final radiusY = selected ? 105.0 : 164.0;
  return Offset(
    center.dx + math.cos(angle) * radiusX,
    center.dy + math.sin(angle) * radiusY,
  );
}

class _AnchorNode extends StatelessWidget {
  final TasteAnchor anchor;
  final bool selected;
  final Color accent;
  final Duration duration;
  final VoidCallback onPressed;

  const _AnchorNode({
    required this.anchor,
    required this.selected,
    required this.accent,
    required this.duration,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      label: selected ? 'Remove ${anchor.name}' : 'Add ${anchor.name}',
      onPressed: onPressed,
      radius: BorderRadius.circular(12),
      builder: (context, hovered) => AnimatedScale(
        scale: selected ? 1.08 : (hovered ? 1.05 : 0.92),
        duration: duration,
        curve: Curves.easeOutCubic,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected
                      ? accent
                      : Colors.white.withOpacity(hovered ? 0.3 : 0.12),
                  width: selected ? 2 : 1,
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: ClipOval(
                  child: Artwork(
                    url: anchor.sample.artUrl,
                    size: selected ? 52 : 44,
                    radius: 0,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 5),
            Text(
              anchor.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: AppFont.small,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                color: selected
                    ? AppConstants.textPrimary
                    : AppConstants.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TasteFieldPainter extends CustomPainter {
  final Offset center;
  final List<Offset> points;
  final List<bool> active;
  final Color accent;

  const _TasteFieldPainter({
    required this.center,
    required this.points,
    required this.active,
    required this.accent,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final orbit = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = Colors.white.withOpacity(0.055);
    canvas.drawOval(
      Rect.fromCenter(
        center: center,
        width: size.width * 0.55,
        height: size.height * 0.58,
      ),
      orbit,
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: center,
        width: size.width * 0.88,
        height: size.height * 0.9,
      ),
      orbit,
    );
    for (var i = 0; i < points.length; i++) {
      if (!active[i]) continue;
      final line = Paint()
        ..strokeWidth = 1.5
        ..color = accent.withOpacity(0.48);
      canvas.drawLine(center, points[i], line);
      canvas.drawCircle(points[i], 2.5, line);
    }
  }

  @override
  bool shouldRepaint(_TasteFieldPainter oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.active != active ||
      oldDelegate.accent != accent;
}

class _ResultsHeader extends StatelessWidget {
  final int? count;
  final Color accent;
  final VoidCallback onRefresh;
  final VoidCallback? onPlay;

  const _ResultsHeader({
    required this.count,
    required this.accent,
    required this.onRefresh,
    required this.onPlay,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Your experiment', style: AppText.sectionTitle),
              const SizedBox(height: 3),
              Text(
                count == null ? 'Calibrating recommendations…' : '$count songs shaped by your anchors',
                style: AppText.meta,
              ),
            ],
          ),
        ),
        IconAction(
          icon: LucideIcons.refreshCw,
          tooltip: 'Run another experiment',
          onPressed: onRefresh,
        ),
        if (onPlay != null) ...[
          const SizedBox(width: 8),
          PillButton(
            label: 'Play mix',
            icon: LucideIcons.play,
            primary: true,
            color: accent,
            onPressed: onPlay!,
          ),
        ],
      ],
    );
  }
}

String _adventureCopy(double value) {
  if (value < 0.25) return 'Staying close to the artists you pulled in.';
  if (value < 0.6) return 'Balancing familiar voices with nearby discoveries.';
  if (value < 0.85) return 'Reaching deeper into each artist’s musical neighborhood.';
  return 'Taking the longest route to something unexpected.';
}
