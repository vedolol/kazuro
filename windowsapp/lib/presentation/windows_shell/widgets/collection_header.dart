import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/core/theme/dynamic_theme_provider.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:ascent_core/presentation/ui.dart';

/// Size of the cover in a [CollectionHeader].
const collectionCoverSize = 200.0;

/// The top of a playlist, album or library page: a large cover, the title,
/// details and actions, on a wash of the cover's color.
class CollectionHeader extends ConsumerWidget {
  final Widget cover;

  /// The header's colors come from this picture, or else from [color].
  final String? coverUrl;
  final Color? color;

  /// What the page is: "Playlist", "Album"…
  final String kind;
  final String title;
  final String? description;

  /// Shown under the title, e.g. "Artist · 2024 · 12 songs".
  final Widget? details;

  /// The row of buttons; gets the accent taken from the cover.
  final Widget Function(Color accent)? actions;

  const CollectionHeader({
    super.key,
    required this.cover,
    required this.kind,
    required this.title,
    this.coverUrl,
    this.color,
    this.description,
    this.details,
    this.actions,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:tone, :accent) = watchCoverColors(ref, coverUrl, fallback: color);

    final wash = tone == null ? AppConstants.brandViolet : toneDown(tone);
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 20, 32, 20),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 500),
        padding: const EdgeInsets.all(28),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppConstants.radiusPanel + 4),
          border: Border.all(color: AppConstants.glassBorder),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              wash.withOpacity(0.75),
              wash.withOpacity(0.25),
              AppConstants.glass,
            ],
            stops: const [0, 0.55, 1],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.45),
                        blurRadius: 32,
                        offset: const Offset(0, 12),
                      ),
                    ],
                  ),
                  child: cover,
                ),
                const SizedBox(width: 28),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(kind.toUpperCase(), style: AppText.overline),
                      const SizedBox(height: 8),
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: title.length > 32
                            ? AppText.heroTitle.copyWith(
                                fontSize: AppFont.display,
                                letterSpacing: -0.6,
                              )
                            : AppText.heroTitle,
                      ),
                      if (description != null &&
                          description!.trim().isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          description!.trim(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.meta,
                        ),
                      ],
                      if (details != null) ...[
                        const SizedBox(height: 10),
                        details!,
                      ],
                    ],
                  ),
                ),
              ],
            ),
            if (actions != null) ...[
              const SizedBox(height: 24),
              actions!(accent),
            ],
          ],
        ),
      ),
    );
  }
}

/// "12 songs · 48 min" in the header's details style.
class CollectionDetails extends StatelessWidget {
  final List<String> parts;
  final Widget? leading;

  const CollectionDetails({super.key, required this.parts, this.leading});

  @override
  Widget build(BuildContext context) {
    final text = parts.where((p) => p.isNotEmpty).join('  ·  ');
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ?leading,
        Text(
          leading != null && text.isNotEmpty ? '  ·  $text' : text,
          style: const TextStyle(
            fontSize: AppFont.body,
            color: AppConstants.textSecondary,
          ),
        ),
      ],
    );
  }
}

/// The big round Play button of a collection; shows Pause while this
/// collection is the one playing.
class CollectionPlayButton extends ConsumerWidget {
  final List<MusicTrack> tracks;
  final String? source;
  final Color accent;
  final double size;

  const CollectionPlayButton({
    super.key,
    required this.tracks,
    required this.source,
    required this.accent,
    this.size = 54,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playingThis = ref.watch(
      audioPlayerProvider.select(
        (p) => source != null && p.source == source && p.hasTrack,
      ),
    );
    final isPlaying = ref.watch(audioPlayerProvider.select((p) => p.isPlaying));
    final player = ref.read(audioPlayerProvider.notifier);
    return Tooltip(
      message: playingThis && isPlaying ? 'Pause' : 'Play',
      excludeFromSemantics: true,
      waitDuration: const Duration(milliseconds: 600),
      child: PlayButton(
        isPlaying: playingThis && isPlaying,
        size: size,
        color: accent,
        onPressed: () => playingThis
            ? player.togglePlayPause()
            : player.playAll(tracks, source: source),
      ),
    );
  }
}

/// Shuffle-play button next to [CollectionPlayButton].
class CollectionShuffleButton extends ConsumerWidget {
  final List<MusicTrack> tracks;
  final String? source;

  const CollectionShuffleButton({
    super.key,
    required this.tracks,
    required this.source,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return IconAction(
      icon: LucideIcons.shuffle,
      size: 22,
      tooltip: 'Shuffle play',
      onPressed: () => ref
          .read(audioPlayerProvider.notifier)
          .playAll(tracks, source: source, shuffle: true),
    );
  }
}

/// What a collection page shows while it loads: header and rows in gray.
class CollectionSkeleton extends StatelessWidget {
  final bool round;

  const CollectionSkeleton({super.key, this.round = false});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      child: SkeletonPulse(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(32, 36, 32, 22),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  SkeletonBox(
                    width: collectionCoverSize,
                    height: collectionCoverSize,
                    radius: 8,
                    circle: round,
                  ),
                  const SizedBox(width: 28),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SkeletonBox(width: 70, height: 10),
                        SizedBox(height: 14),
                        SkeletonBox(width: 320, height: 34, radius: 6),
                        SizedBox(height: 14),
                        SkeletonBox(width: 220, height: 12),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(32, 2, 32, 18),
              child: SkeletonBox(width: 54, height: 54, circle: true),
            ),
            for (var i = 0; i < 8; i++)
              const SkeletonRow(
                artSize: 40,
                padding: EdgeInsets.symmetric(horizontal: 32, vertical: 8),
              ),
          ],
        ),
      ),
    );
  }
}
