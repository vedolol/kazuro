import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_core/application/listen_along_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/core/theme/dynamic_theme_provider.dart';
import 'package:ascent_core/presentation/listen_along_ui.dart';
import 'package:ascent_core/presentation/playback_speed_button.dart';
import 'package:ascent_core/presentation/ui.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:ascent_core/application/artist_credits.dart';
import 'package:ascent_core/presentation/artists_text.dart';

import '../widgets/add_to_playlist_dialog.dart';
import '../widgets/artwork_backdrop.dart';
import '../widgets/device_picker_button.dart';
import '../widgets/song_menu.dart';
import '../widgets/discovery_widgets.dart';
import '../widgets/side_swipe.dart';
import '../widgets/word_synced_lyric_widget.dart';

/// The full player: artwork or synced lyrics, controls and the queue.
class NowPlayingPage extends ConsumerStatefulWidget {
  const NowPlayingPage({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context, rootNavigator: true).push(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 380),
        reverseTransitionDuration: const Duration(milliseconds: 300),
        pageBuilder: (_, _, _) => const NowPlayingPage(),
        transitionsBuilder: (_, animation, _, child) => SlideTransition(
          position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(
            CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            ),
          ),
          child: child,
        ),
      ),
    );
  }

  @override
  ConsumerState<NowPlayingPage> createState() => _NowPlayingPageState();
}

class _NowPlayingPageState extends ConsumerState<NowPlayingPage> {
  bool _showLyrics = false;

  void _close() => Navigator.of(context).maybePop();

  @override
  Widget build(BuildContext context) {
    final player = ref.watch(audioPlayerProvider);
    final theme = ref.watch(dynamicThemeProvider);
    final track = player.currentTrack;

    if (track == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _close());
      return const Scaffold();
    }

    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          ArtworkBackdrop(artUrl: track.artUrl, tint: theme.dominantColor),
          SafeArea(
            child: Column(
              children: [
                _TopBar(onClose: _close, track: track),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 300),
                    child: _showLyrics
                        ? _LyricsView(
                            key: const ValueKey('lyrics'),
                            track: track,
                          )
                        : _CoverView(
                            key: const ValueKey('cover'),
                            track: track,
                            onSwipeDown: _close,
                          ),
                  ),
                ),
                _Controls(
                  accent: theme.accentColor,
                  showLyrics: _showLyrics,
                  onToggleLyrics: () =>
                      setState(() => _showLyrics = !_showLyrics),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TopBar extends ConsumerWidget {
  final VoidCallback onClose;
  final MusicTrack track;

  const _TopBar({required this.onClose, required this.track});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guest = ref.watch(listenAlongProvider).isGuest;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(
              LucideIcons.chevronDown,
              size: 26,
              color: AppConstants.textPrimary,
            ),
            tooltip: 'Close',
            onPressed: onClose,
          ),
          const Expanded(
            child: Text(
              'Now playing',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: AppFont.caption,
                fontWeight: FontWeight.w600,
                color: AppConstants.textSecondary,
              ),
            ),
          ),
          const ListenAlongButton(size: 20),
          if (!guest) ...[
            PlaybackSpeedButton(
              speed: ref.watch(audioPlayerProvider.select((p) => p.speed)),
              onChanged: ref.read(audioPlayerProvider.notifier).setSpeed,
              compact: true,
              preservePitch: ref.watch(
                audioPlayerProvider.select((p) => p.preservePitch),
              ),
              onPreservePitchChanged: ref
                  .read(audioPlayerProvider.notifier)
                  .setPreservePitch,
            ),
            const SizedBox(width: 2),
          ],
          const _SleepButton(),
          IconButton(
            icon: const Icon(
              LucideIcons.ellipsisVertical,
              size: 22,
              color: AppConstants.textPrimary,
            ),
            tooltip: 'More',
            onPressed: () => showSongMenu(
              context: context,
              ref: ref,
              track: track,
              inList: false,
            ),
          ),
        ],
      ),
    );
  }
}

class _CoverView extends ConsumerWidget {
  final MusicTrack track;
  final VoidCallback onSwipeDown;

  const _CoverView({super.key, required this.track, required this.onSwipeDown});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isLiked = ref.watch(
      libraryControllerProvider.select((s) => s.isTrackLiked(track)),
    );
    final notice = ref.watch(audioPlayerProvider.select((p) => p.notice));
    final isPlaying = ref.watch(audioPlayerProvider.select((p) => p.isPlaying));
    final glow = ref.watch(dynamicThemeProvider.select((t) => t.dominantColor));
    final controller = ref.read(audioPlayerProvider.notifier);
    final artists = watchArtistNames(ref, track);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragEnd: (d) {
        if ((d.primaryVelocity ?? 0) > 300) onSwipeDown();
      },
      onLongPress: () {
        HapticFeedback.mediumImpact();
        showSongMenu(context: context, ref: ref, track: track, inList: false);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final size = constraints.biggest.shortestSide.clamp(
                      160.0,
                      420.0,
                    );
                    // Sideways to skip; smaller while paused; a glow of
                    // the artwork's color underneath
                    return SideSwipe(
                      threshold: 90,
                      fade: true,
                      onSwipeLeft: controller.next,
                      onSwipeRight: controller.previous,
                      child: AnimatedScale(
                        scale: isPlaying ? 1 : 0.86,
                        duration: const Duration(milliseconds: 420),
                        curve: Curves.easeOutBack,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 600),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            boxShadow: [
                              BoxShadow(
                                color: accentFrom(glow)
                                    .withOpacity(isPlaying ? 0.32 : 0.16),
                                blurRadius: 60,
                                spreadRadius: -6,
                                offset: const Offset(0, 22),
                              ),
                              BoxShadow(
                                color: Colors.black.withOpacity(0.45),
                                blurRadius: 24,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: Hero(
                            tag: 'now-playing-art',
                            child: Artwork(
                              url: track.artUrl,
                              size: size,
                              radius: 10,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: AppFont.headline,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                          color: AppConstants.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        notice ?? artists,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: AppFont.bodyLarge,
                          color: notice != null
                              ? AppConstants.textTertiary
                              : AppConstants.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: HeartPop(
                    liked: isLiked,
                    child: Icon(
                      LucideIcons.heart,
                      size: 24,
                      fill: isLiked ? 1 : 0,
                      color: isLiked
                          ? AppConstants.liked
                          : AppConstants.textPrimary,
                    ),
                  ),
                  tooltip: isLiked
                      ? 'Remove from Liked songs'
                      : 'Save to Liked songs',
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    ref
                        .read(libraryControllerProvider.notifier)
                        .toggleLikeTrack(track);
                  },
                ),
                IconButton(
                  icon: const Icon(
                    LucideIcons.listPlus,
                    size: 24,
                    color: AppConstants.textPrimary,
                  ),
                  tooltip: 'Add to playlist',
                  onPressed: () => AddToPlaylistDialog.show(context, track),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _LyricsView extends StatelessWidget {
  final MusicTrack track;

  const _LyricsView({super.key, required this.track});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
          child: Row(
            children: [
              Artwork(url: track.artUrl, size: 44, radius: 5),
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
                        fontSize: AppFont.bodyLarge,
                        fontWeight: FontWeight.w600,
                        color: AppConstants.textPrimary,
                      ),
                    ),
                    ArtistsText(
                      track,
                      style: const TextStyle(
                        fontSize: AppFont.caption,
                        color: AppConstants.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        // Also shows the loading and "no lyrics" states
        const Expanded(
          child: WordSyncedLyricWidget(fontSize: AppFont.headline),
        ),
      ],
    );
  }
}

class _Controls extends ConsumerWidget {
  final Color accent;
  final bool showLyrics;
  final VoidCallback onToggleLyrics;

  const _Controls({
    required this.accent,
    required this.showLyrics,
    required this.onToggleLyrics,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(audioPlayerProvider);
    final listen = ref.watch(listenAlongProvider);
    final controller = ref.read(audioPlayerProvider.notifier);
    Color toggled(bool on) => on ? accent : AppConstants.textSecondary;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
      child: Column(
        children: [
          if (listen.isGuest)
            ListenAlongTransport(accent: accent)
          else ...[
            SeekBar(
              position: player.position,
              duration: player.duration,
              buffered: player.buffered,
              color: accent,
              onSeek: controller.seek,
            ),
            const SizedBox(height: 6),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  icon: Icon(
                    LucideIcons.shuffle,
                    size: 22,
                    color: toggled(player.isShuffle),
                  ),
                  tooltip: 'Shuffle',
                  onPressed: controller.toggleShuffle,
                ),
                IconButton(
                  icon: const Icon(
                    LucideIcons.skipBack,
                    size: 30,
                    color: AppConstants.textPrimary,
                  ),
                  tooltip: 'Previous',
                  onPressed: controller.previous,
                ),
                PlayButton(
                  isPlaying: player.isPlaying,
                  isLoading: player.isBuffering,
                  size: 68,
                  onPressed: controller.togglePlayPause,
                ),
                IconButton(
                  icon: const Icon(
                    LucideIcons.skipForward,
                    size: 30,
                    color: AppConstants.textPrimary,
                  ),
                  tooltip: 'Next',
                  onPressed: controller.next,
                ),
                IconButton(
                  icon: Icon(
                    player.repeatMode == PlaybackRepeatMode.one
                        ? LucideIcons.repeat1
                        : LucideIcons.repeat,
                    size: 22,
                    color: toggled(player.repeatMode != PlaybackRepeatMode.off),
                  ),
                  tooltip: 'Repeat',
                  onPressed: controller.togglePlaybackRepeatMode,
                ),
              ],
            ),
          ],
          const SizedBox(height: 4),
          Row(
            children: [
              TextButton.icon(
                icon: Icon(
                  LucideIcons.micVocal,
                  size: 18,
                  color: toggled(showLyrics),
                ),
                label: Text(
                  'Lyrics',
                  style: TextStyle(color: toggled(showLyrics)),
                ),
                onPressed: onToggleLyrics,
              ),
              const Spacer(),
              if (!listen.isGuest) ...[
                const DevicePickerButton(),
                const SizedBox(width: 8),
              ],
              TextButton.icon(
                icon: const Icon(
                  LucideIcons.listMusic,
                  size: 18,
                  color: AppConstants.textSecondary,
                ),
                label: const Text(
                  'Queue',
                  style: TextStyle(color: AppConstants.textSecondary),
                ),
                onPressed: () => _showQueue(context),
              ),
            ],
          ),
          if (player.isRemote) ...[
            const SizedBox(height: 2),
            Row(
              children: [
                const Icon(
                  LucideIcons.volume2,
                  size: 18,
                  color: AppConstants.textSecondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Slider(
                    value: player.volume,
                    onChanged: controller.setVolume,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  void _showQueue(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.92,
        builder: (_, scrollController) =>
            _QueueSheet(scrollController: scrollController),
      ),
    );
  }
}

class _QueueSheet extends ConsumerStatefulWidget {
  final ScrollController scrollController;

  const _QueueSheet({required this.scrollController});

  @override
  ConsumerState<_QueueSheet> createState() => _QueueSheetState();
}

class _QueueSheetState extends ConsumerState<_QueueSheet> {
  bool _history = false;

  void _undoable(String message, VoidCallback undo) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          action: SnackBarAction(label: 'Undo', onPressed: undo),
        ),
      );
  }

  Future<void> _saveQueue(List<MusicTrack> tracks) async {
    if (tracks.isEmpty) return;
    final now = DateTime.now();
    final playlist = await ref
        .read(libraryControllerProvider.notifier)
        .addPlaylist('Queue · ${now.day}/${now.month}', tracks);
    if (mounted) showToast(context, 'Saved to ${playlist.name}');
  }

  @override
  Widget build(BuildContext context) {
    final player = ref.watch(audioPlayerProvider);
    final accent = ref.watch(dynamicThemeProvider.select((t) => t.accentColor));
    final controller = ref.read(audioPlayerProvider.notifier);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
          child: Row(
            children: [
              _QueueTab(
                label: 'Queue',
                count: player.queue.length,
                selected: !_history,
                onTap: () => setState(() => _history = false),
              ),
              const SizedBox(width: 6),
              _QueueTab(
                label: 'History',
                count: player.history.length,
                selected: _history,
                onTap: () => setState(() => _history = true),
              ),
              const Spacer(),
              if (!_history) ...[
                IconButton(
                  icon: const Icon(LucideIcons.listPlus, size: 19),
                  tooltip: 'Save queue as playlist',
                  onPressed: () => _saveQueue(player.queue),
                ),
                if (player.currentIndex >= 0 &&
                    player.currentIndex < player.queue.length - 1)
                  IconButton(
                    icon: const Icon(LucideIcons.listX, size: 19),
                    tooltip: 'Clear upcoming',
                    onPressed: () {
                      controller.clearUpcoming();
                      _undoable(
                        'Cleared upcoming songs',
                        controller.undoQueueChange,
                      );
                    },
                  ),
                if (player.queue.length > 1)
                  IconButton(
                    icon: const Icon(LucideIcons.trash2, size: 19),
                    tooltip: 'Clear queue',
                    onPressed: () {
                      controller.clearQueue();
                      _undoable(
                        'Cleared the queue',
                        controller.undoQueueChange,
                      );
                    },
                  ),
              ],
            ],
          ),
        ),
        Expanded(
          child: _history
              ? ListView.builder(
                  controller: widget.scrollController,
                  padding: const EdgeInsets.only(bottom: 20),
                  itemCount: player.history.length,
                  itemBuilder: (context, index) {
                    final item = player.history[index];
                    return ListTile(
                      contentPadding: const EdgeInsets.only(
                        left: 20,
                        right: 12,
                      ),
                      leading: Artwork(url: item.artUrl, size: 44, radius: 4),
                      title: Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: AppFont.bodyLarge,
                          color: AppConstants.textPrimary,
                        ),
                      ),
                      subtitle: ArtistsText(
                        item,
                        style: const TextStyle(
                          fontSize: AppFont.caption,
                          color: AppConstants.textSecondary,
                        ),
                      ),
                      onTap: () => controller.playTrack(item),
                    );
                  },
                )
              : player.queue.isEmpty
              ? const EmptyState(
                  icon: LucideIcons.listMusic,
                  title: 'Your queue is empty',
                )
              : ReorderableListView.builder(
                  scrollController: widget.scrollController,
                  buildDefaultDragHandles: false,
                  itemCount: player.queue.length,
                  onReorder: (oldIndex, newIndex) {
                    if (newIndex > oldIndex) newIndex -= 1;
                    controller.reorderQueue(oldIndex, newIndex);
                  },
                  itemBuilder: (context, index) {
                    final item = player.queue[index];
                    final isCurrent = index == player.currentIndex;
                    return ListTile(
                      key: ValueKey('queue_${item.id}_$index'),
                      contentPadding: const EdgeInsets.only(left: 20, right: 4),
                      leading: Artwork(url: item.artUrl, size: 44, radius: 4),
                      title: Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: AppFont.bodyLarge,
                          color: isCurrent ? accent : AppConstants.textPrimary,
                        ),
                      ),
                      subtitle: ArtistsText(
                        item,
                        style: const TextStyle(
                          fontSize: AppFont.caption,
                          color: AppConstants.textSecondary,
                        ),
                      ),
                      onTap: () => controller.playTrack(item),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (!isCurrent)
                            IconButton(
                              icon: const Icon(
                                LucideIcons.x,
                                size: 18,
                                color: AppConstants.textTertiary,
                              ),
                              tooltip: 'Remove',
                              onPressed: () {
                                controller.removeFromQueue(index);
                                _undoable(
                                  'Removed from queue',
                                  controller.undoQueueChange,
                                );
                              },
                            ),
                          ReorderableDragStartListener(
                            index: index,
                            child: const Padding(
                              padding: EdgeInsets.all(12),
                              child: Icon(
                                LucideIcons.gripVertical,
                                size: 18,
                                color: AppConstants.textTertiary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _QueueTab extends StatelessWidget {
  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  const _QueueTab({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? Colors.white.withOpacity(0.08) : Colors.transparent,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(
          '$label $count',
          style: TextStyle(
            fontSize: AppFont.body,
            fontWeight: FontWeight.w600,
            color: selected
                ? AppConstants.textPrimary
                : AppConstants.textSecondary,
          ),
        ),
      ),
    );
  }
}

/// Moon button: sleep timer; shows the minutes left while it's set.
class _SleepButton extends ConsumerStatefulWidget {
  const _SleepButton();

  @override
  ConsumerState<_SleepButton> createState() => _SleepButtonState();
}

class _SleepButtonState extends ConsumerState<_SleepButton> {
  Timer? _clock;

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sleepAt = ref.watch(audioPlayerProvider.select((p) => p.sleepAt));
    final afterTrack = ref.watch(
      audioPlayerProvider.select((p) => p.sleepAfterTrack),
    );
    if (sleepAt != null && _clock == null) {
      _clock = Timer.periodic(const Duration(seconds: 15), (_) {
        if (mounted) setState(() {});
      });
    } else if (sleepAt == null) {
      _clock?.cancel();
      _clock = null;
    }
    final on = sleepAt != null || afterTrack;
    final minutes = sleepAt == null
        ? null
        : (sleepAt.difference(DateTime.now()).inSeconds / 60).ceil();
    return TextButton.icon(
      style: TextButton.styleFrom(
        minimumSize: const Size(40, 40),
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      icon: Icon(
        on ? LucideIcons.moonStar : LucideIcons.moon,
        size: 20,
        color: on ? AppConstants.textPrimary : AppConstants.textSecondary,
      ),
      label: Text(
        minutes != null ? '$minutes min' : (afterTrack ? 'End' : ''),
        style: const TextStyle(
          fontSize: AppFont.small,
          color: AppConstants.textPrimary,
        ),
      ),
      onPressed: () => showSleepTimerSheet(context, ref),
    );
  }
}
