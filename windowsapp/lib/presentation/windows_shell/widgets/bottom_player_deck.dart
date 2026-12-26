import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/appearance_controller.dart';
import 'package:ascent_core/application/audio_player_controller.dart';

import '../../../application/download_controller.dart';

import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_core/application/listen_along_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/core/theme/dynamic_theme_provider.dart';
import 'package:ascent_core/presentation/listen_along_ui.dart';
import 'package:ascent_core/presentation/playback_speed_button.dart';
import 'package:ascent_core/presentation/kazuro_ui.dart';
import 'package:ascent_core/presentation/ui.dart';
import 'package:ascent_core/domain/models/music_track.dart';

import 'add_to_playlist_dialog.dart';
import 'artist_profile_view.dart';
import 'device_picker_button.dart';
import 'download_dialog.dart';
import 'mini_player.dart';
import 'sleep_timer_button.dart';
import 'track_context_menu.dart';

class BottomPlayerDeck extends ConsumerStatefulWidget {
  final VoidCallback onToggleFullscreen;
  final VoidCallback onToggleRightPane;
  final bool isRightPaneOpen;

  const BottomPlayerDeck({
    super.key,
    required this.onToggleFullscreen,
    required this.onToggleRightPane,
    required this.isRightPaneOpen,
  });

  @override
  ConsumerState<BottomPlayerDeck> createState() => _BottomPlayerDeckState();
}

class _BottomPlayerDeckState extends ConsumerState<BottomPlayerDeck> {
  double _lastVolume = 0.85;

  @override
  Widget build(BuildContext context) {
    final player = ref.watch(audioPlayerProvider);
    final accent = ref.watch(dynamicThemeProvider.select((t) => t.accentColor));
    final legacy = ref.watch(
      appearanceSettingsProvider.select((a) => a.legacyUi),
    );

    if (legacy) {
      return AppearanceSurface(
        color: AppConstants.surface,
        opacityScale: 0.8,
        radiusScale: 0,
        blurEnabled: false,
        child: SizedBox(
          height: AppConstants.playerBarHeight * context.uiScale,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 16 * context.uiScale),
            child: Row(
              children: [
                Expanded(flex: 3, child: _buildNowPlaying(player)),
                Expanded(flex: 4, child: _buildTransport(player, accent)),
                Expanded(flex: 3, child: _buildRightControls(player)),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 * context.uiScale),
      child: Container(
        height: AppConstants.playerBarHeight * context.uiScale,
        decoration: floatingDecoration(),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            // A faint glow of the song's colour along the left edge
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      AppConstants.accentBlue.withOpacity(0.18),
                      Colors.transparent,
                    ],
                    stops: const [0, 0.4],
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 12 * context.uiScale),
              child: Row(
                children: [
                  Expanded(flex: 3, child: _buildNowPlaying(player)),
                  Expanded(flex: 4, child: _buildTransport(player, accent)),
                  Expanded(flex: 3, child: _buildRightControls(player)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNowPlaying(AudioPlayerState player) {
    final track = player.currentTrack;
    if (track == null) return const SizedBox.shrink();
    final isLiked = ref.watch(
      libraryControllerProvider.select((s) => s.isTrackLiked(track)),
    );

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapUp: (d) => showTrackMenu(
        context: context,
        ref: ref,
        track: track,
        position: d.globalPosition,
        inList: false,
      ),
      child: Row(
        children: [
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: widget.onToggleFullscreen,
              child: Artwork(
                url: track.artUrl,
                size: 56 * context.uiScale,
                radius: 10,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Flexible(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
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
                const SizedBox(height: 3),
                ArtistLink(track: track),
                if (player.notice != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    player.notice!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppFont.small,
                      color: AppConstants.textTertiary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 6),
          HeartPop(
            liked: isLiked,
            child: IconAction(
              icon: LucideIcons.heart,
              size: 17,
              tooltip: isLiked
                  ? 'Remove from Liked songs'
                  : 'Save to Liked songs',
              color: isLiked ? AppConstants.liked : null,
              onPressed: () => ref
                  .read(libraryControllerProvider.notifier)
                  .toggleLikeTrack(track),
            ),
          ),
          IconAction(
            icon: LucideIcons.listPlus,
            size: 17,
            tooltip: 'Add to playlist',
            onPressed: () => AddToPlaylistDialog.show(context, track),
          ),
          _DownloadButton(track: track),
        ],
      ),
    );
  }

  Widget _buildTransport(AudioPlayerState player, Color accent) {
    final controller = ref.read(audioPlayerProvider.notifier);
    final hasTrack = player.hasTrack;
    if (ref.watch(listenAlongProvider).isGuest) {
      return ListenAlongTransport(accent: accent, compact: true);
    }

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconAction(
              icon: LucideIcons.shuffle,
              size: 16,
              tooltip: 'Shuffle',
              active: player.isShuffle,
              activeColor: accent,
              onPressed: controller.toggleShuffle,
            ),
            const SizedBox(width: 6),
            IconAction(
              icon: LucideIcons.skipBack,
              size: 19,
              tooltip: 'Previous',
              onPressed: controller.previous,
            ),
            const SizedBox(width: 10),
            PlayButton(
              isPlaying: player.isPlaying,
              isLoading: player.isBuffering && hasTrack,
              size: 36,
              onPressed: controller.togglePlayPause,
            ),
            const SizedBox(width: 10),
            IconAction(
              icon: LucideIcons.skipForward,
              size: 19,
              tooltip: 'Next',
              onPressed: controller.next,
            ),
            const SizedBox(width: 6),
            IconAction(
              icon: player.repeatMode == PlaybackRepeatMode.one
                  ? LucideIcons.repeat1
                  : LucideIcons.repeat,
              size: 16,
              tooltip: switch (player.repeatMode) {
                PlaybackRepeatMode.off => 'Repeat',
                PlaybackRepeatMode.all => 'Repeat one',
                PlaybackRepeatMode.one => 'Repeat off',
              },
              active: player.repeatMode != PlaybackRepeatMode.off,
              activeColor: accent,
              onPressed: controller.togglePlaybackRepeatMode,
            ),
          ],
        ),
        const SizedBox(height: 2),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: SeekBar(
            position: player.position,
            duration: player.duration,
            buffered: player.buffered,
            color: accent,
            onSeek: hasTrack ? controller.seek : (_) {},
          ),
        ),
      ],
    );
  }

  Widget _buildRightControls(AudioPlayerState player) {
    final controller = ref.read(audioPlayerProvider.notifier);
    final guest = ref.watch(listenAlongProvider).isGuest;

    // Narrow windows drop the less-used buttons (they stay in Settings and
    // the full-screen player) and shorten the volume slider
    return LayoutBuilder(
      builder: (context, box) {
        final roomy = box.maxWidth >= 380;
        return Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (!guest && roomy) ...[
              PlaybackSpeedButton(
                speed: player.speed,
                onChanged: controller.setSpeed,
                compact: true,
                preservePitch: player.preservePitch,
                onPreservePitchChanged: controller.setPreservePitch,
              ),
              const SizedBox(width: 4),
            ],
            if (roomy) const SleepTimerButton(),
            ListenAlongButton(),
            if (!guest) const DevicePickerButton(),
            IconAction(
              icon: LucideIcons.listMusic,
              size: 17,
              tooltip: widget.isRightPaneOpen ? 'Hide queue' : 'Show queue',
              active: widget.isRightPaneOpen,
              onPressed: widget.onToggleRightPane,
            ),
            IconAction(
              icon: player.volume == 0
                  ? LucideIcons.volumeX
                  : (player.volume < 0.5
                        ? LucideIcons.volume1
                        : LucideIcons.volume2),
              size: 17,
              tooltip: player.volume == 0 ? 'Unmute' : 'Mute',
              onPressed: () {
                if (player.volume > 0) {
                  _lastVolume = player.volume;
                  controller.setVolume(0);
                } else {
                  controller.setVolume(_lastVolume > 0 ? _lastVolume : 0.85);
                }
              },
            ),
            SizedBox(
              width: roomy ? 100 : 64,
              child: SliderTheme(
                data: SliderThemeData(
                  trackHeight: 3,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 5,
                    elevation: 0,
                    pressedElevation: 0,
                  ),
                  overlayShape: SliderComponentShape.noOverlay,
                  activeTrackColor: AppConstants.textPrimary,
                  inactiveTrackColor: Colors.white.withOpacity(0.12),
                  thumbColor: AppConstants.textPrimary,
                ),
                child: Slider(
                  value: player.volume,
                  onChanged: controller.setVolume,
                ),
              ),
            ),
            const SizedBox(width: 4),
            IconAction(
              icon: LucideIcons.pictureInPicture2,
              size: 16,
              tooltip: 'Mini player',
              onPressed: () => ref.read(miniPlayerProvider.notifier).enter(),
            ),
            IconAction(
              icon: LucideIcons.maximize2,
              size: 16,
              tooltip: 'Full screen (F11)',
              onPressed: widget.onToggleFullscreen,
            ),
          ],
        );
      },
    );
  }
}

/// Downloads the playing song to the PC; shows progress while it runs.
class _DownloadButton extends ConsumerWidget {
  final MusicTrack track;

  const _DownloadButton({required this.track});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final job = ref.watch(
      downloadControllerProvider.select((d) => d.jobFor(track.id)),
    );
    if (job != null && job.isActive) {
      final label = switch (job.stage) {
        DownloadStage.finding => 'Finding the song…',
        DownloadStage.preparingConverter => 'Getting the MP3 converter…',
        DownloadStage.downloading => 'Downloading…',
        DownloadStage.converting => 'Converting…',
        _ => '',
      };
      return Tooltip(
        message: job.progress == null
            ? label
            : '$label ${(job.progress! * 100).round()}%',
        child: Padding(
          padding: const EdgeInsets.all(9),
          child: SizedBox(
            width: 15,
            height: 15,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              value: job.progress,
              color: AppConstants.textPrimary,
              backgroundColor: AppConstants.border,
            ),
          ),
        ),
      );
    }
    final done = job?.stage == DownloadStage.done;
    return IconAction(
      icon: done ? LucideIcons.circleCheck : LucideIcons.download,
      size: 17,
      tooltip: done ? 'Downloaded · click to show in folder' : 'Download',
      onPressed: done
          ? () => DownloadController.showInFolder(job!.path!)
          : () => DownloadDialog.show(context, track),
    );
  }
}
