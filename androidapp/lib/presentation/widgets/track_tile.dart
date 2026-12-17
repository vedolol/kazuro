import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/application/offline_manager.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/core/theme/dynamic_theme_provider.dart';
import 'package:ascent_core/presentation/ui.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:ascent_core/application/artist_credits.dart';

import 'side_swipe.dart';
import 'song_menu.dart';

/// Tapping the current song pauses/resumes it; any other song starts with
/// [queue] as the queue.
void playFromList(
  WidgetRef ref,
  MusicTrack track,
  List<MusicTrack> queue, {
  String? source,
}) {
  final player = ref.read(audioPlayerProvider);
  if (player.currentTrack?.id == track.id) {
    ref.read(audioPlayerProvider.notifier).togglePlayPause();
  } else {
    ref
        .read(audioPlayerProvider.notifier)
        .playTrack(track, newQueue: queue, source: source);
  }
}

/// The song's artwork; while it's the current song, with bouncing bars on it.
class _TileArt extends StatelessWidget {
  final String? url;
  final double size;
  final bool isCurrent;
  final bool isPlaying;
  final Color accent;

  const _TileArt({
    required this.url,
    required this.size,
    required this.isCurrent,
    required this.isPlaying,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) {
    if (!isCurrent) return Artwork(url: url, size: size, radius: 5);
    return Stack(
      children: [
        Artwork(url: url, size: size, radius: 5),
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.5),
              borderRadius: BorderRadius.circular(5),
            ),
            child: Center(
              child: PlayingBars(
                playing: isPlaying,
                color: accent,
                size: size * 0.36,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A song in a list: tap to play, long-press or ⋯ for actions, swipe right
/// to play it next.
class TrackTile extends ConsumerWidget {
  final MusicTrack track;
  final List<MusicTrack> queue;
  final String? playlistId;
  final String? source;

  const TrackTile({
    super.key,
    required this.track,
    required this.queue,
    this.playlistId,
    this.source,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isCurrent = ref.watch(
      audioPlayerProvider.select((p) => p.currentTrack?.id == track.id),
    );
    final isPlaying = ref.watch(
      audioPlayerProvider.select(
        (p) => p.currentTrack?.id == track.id && p.isPlaying,
      ),
    );
    final accent = ref.watch(dynamicThemeProvider.select((t) => t.accentColor));
    final artists = watchArtistNames(ref, track);
    final offline = ref.watch(
      offlineManagerProvider.select(
        (o) => (
          saved: o.isDownloaded(track.id),
          progress: o.isDownloading(track.id) ? o.progress[track.id] : null,
          failed: o.failed.contains(track.id),
        ),
      ),
    );
    void menu() => showSongMenu(
      context: context,
      ref: ref,
      track: track,
      playlistId: playlistId,
    );

    return SideSwipe(
      threshold: 72,
      onSwipeRight: () {
        ref.read(audioPlayerProvider.notifier).insertNextInQueue(track);
        showToast(context, 'Playing next: ${track.title}');
      },
      background: (progress, _) => ColoredBox(
        color: Color.lerp(
          AppConstants.surfaceRaised,
          toneDown(accent),
          progress,
        )!,
        child: OverflowBox(
          alignment: Alignment.centerLeft,
          maxWidth: 220,
          child: Padding(
            padding: const EdgeInsets.only(left: 22),
            child: Opacity(
              opacity: 0.4 + progress * 0.6,
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    LucideIcons.listStart,
                    size: 20,
                    color: AppConstants.textPrimary,
                  ),
                  SizedBox(width: 10),
                  Text(
                    'Play next',
                    style: TextStyle(
                      fontSize: AppFont.body,
                      fontWeight: FontWeight.w600,
                      color: AppConstants.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      child: InkWell(
        onTap: () => playFromList(ref, track, queue, source: source),
        onLongPress: () {
          HapticFeedback.mediumImpact();
          menu();
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 4, 8),
          child: Row(
            children: [
              _TileArt(
                url: track.artUrl,
                size: 50,
                isCurrent: isCurrent,
                isPlaying: isPlaying,
                accent: accent,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppFont.bodyLarge,
                        fontWeight: FontWeight.w500,
                        color: isCurrent ? accent : AppConstants.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      track.duration > Duration.zero
                          ? '$artists · ${formatDuration(track.duration)}'
                          : artists,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: AppFont.caption,
                        color: AppConstants.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (offline.saved)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 7),
                  child: Icon(
                    LucideIcons.circleCheck,
                    size: 17,
                    color: AppConstants.success,
                  ),
                )
              else if (offline.progress case final progress?)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      // Spins while waiting for its turn and looking it up
                      value: progress > 0 ? progress : null,
                      color: accent,
                    ),
                  ),
                )
              else if (offline.failed)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 7),
                  child: Tooltip(
                    message: "Couldn't download",
                    child: Icon(
                      LucideIcons.circleAlert,
                      size: 17,
                      color: AppConstants.warning,
                    ),
                  ),
                ),
              IconButton(
                icon: const Icon(
                  LucideIcons.ellipsisVertical,
                  size: 20,
                  color: AppConstants.textSecondary,
                ),
                tooltip: 'More',
                onPressed: menu,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A song on a home-screen shelf.
class TrackCard extends ConsumerWidget {
  final MusicTrack track;
  final List<MusicTrack> queue;

  const TrackCard({super.key, required this.track, required this.queue});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isCurrent = ref.watch(
      audioPlayerProvider.select((p) => p.currentTrack?.id == track.id),
    );
    final isPlaying = ref.watch(
      audioPlayerProvider.select(
        (p) => p.currentTrack?.id == track.id && p.isPlaying,
      ),
    );
    final accent = ref.watch(dynamicThemeProvider.select((t) => t.accentColor));

    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => playFromList(ref, track, queue),
      onLongPress: () {
        HapticFeedback.mediumImpact();
        showSongMenu(context: context, ref: ref, track: track);
      },
      child: SizedBox(
        width: 140,
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  Artwork(url: track.artUrl, size: 128, radius: 8),
                  if (isCurrent)
                    Positioned(
                      left: 8,
                      bottom: 8,
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.6),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: PlayingBars(
                          playing: isPlaying,
                          color: accent,
                          size: 14,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppFont.body,
                  fontWeight: FontWeight.w600,
                  color: isCurrent ? accent : AppConstants.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                watchArtistNames(ref, track),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: AppFont.caption,
                  color: AppConstants.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
