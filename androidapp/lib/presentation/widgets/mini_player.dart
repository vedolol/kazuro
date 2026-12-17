import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/application/appearance_controller.dart';
import 'package:ascent_core/application/listen_along_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/core/theme/dynamic_theme_provider.dart';
import 'package:ascent_core/application/artist_credits.dart';
import 'package:ascent_core/presentation/ui.dart';

import '../pages/now_playing_page.dart';
import 'device_picker_button.dart';
import 'side_swipe.dart';

/// The bar above the bottom navigation while something is loaded, tinted
/// with the artwork's color. Tap or swipe up to open the full player; swipe
/// the song sideways to skip.
class MiniPlayer extends ConsumerWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(audioPlayerProvider);
    final appearance = ref.watch(appearanceSettingsProvider);
    final theme = ref.watch(dynamicThemeProvider);
    final guest = ref.watch(listenAlongProvider).isGuest;
    final track = player.currentTrack;
    if (track == null) return const SizedBox.shrink();
    final artists = watchArtistNames(ref, track);
    final controller = ref.read(audioPlayerProvider.notifier);
    final solidBackground = theme.isExtracted
        ? Color.alphaBlend(
            toneDown(theme.dominantColor).withOpacity(0.85),
            AppConstants.surfaceRaised,
          )
        : AppConstants.surfaceRaised;
    final background = appearance.isFrosted
        ? solidBackground.withOpacity(appearance.surfaceOpacity)
        : solidBackground;

    return GestureDetector(
      onTap: () => NowPlayingPage.open(context),
      onVerticalDragEnd: (d) {
        if ((d.primaryVelocity ?? 0) < -200) NowPlayingPage.open(context);
      },
      child: AnimatedContainer(
        duration: appearance.motion(const Duration(milliseconds: 450)),
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 4),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: AppConstants.glassBorder),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.35),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(9, 9, 4, 9),
              child: Row(
                children: [
                  Expanded(
                    child: SideSwipe(
                      fade: true,
                      threshold: 70,
                      onSwipeLeft: controller.next,
                      onSwipeRight: controller.previous,
                      child: Row(
                        children: [
                          Hero(
                            tag: 'now-playing-art',
                            child: Artwork(
                              url: track.artUrl,
                              size: 46,
                              radius: 12,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: AppFont.body,
                                    fontWeight: FontWeight.w600,
                                    color: AppConstants.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  player.notice ?? artists,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: AppFont.caption,
                                    color: player.notice != null
                                        ? AppConstants.textTertiary
                                        : AppConstants.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (!guest) const DevicePickerButton(),
                  SizedBox(
                    width: 48,
                    height: 48,
                    child: player.isBuffering
                        ? const Padding(
                            padding: EdgeInsets.all(14),
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppConstants.textPrimary,
                            ),
                          )
                        : IconButton(
                            icon: Icon(
                              player.isPlaying
                                  ? LucideIcons.pause
                                  : LucideIcons.play,
                              size: 24,
                              fill: 1,
                              color: AppConstants.textPrimary,
                            ),
                            tooltip: player.isPlaying ? 'Pause' : 'Play',
                            onPressed: controller.togglePlayPause,
                          ),
                  ),
                  if (!guest)
                    IconButton(
                      icon: const Icon(
                        LucideIcons.skipForward,
                        size: 22,
                        fill: 1,
                        color: AppConstants.textPrimary,
                      ),
                      tooltip: 'Next',
                      onPressed: controller.next,
                    ),
                ],
              ),
            ),
            // Thin progress line along the bottom edge
            LinearProgressIndicator(
              value: player.progress,
              minHeight: 2,
              color: theme.accentColor,
              backgroundColor: Colors.white.withOpacity(0.1),
            ),
          ],
        ),
      ),
    );
  }
}
