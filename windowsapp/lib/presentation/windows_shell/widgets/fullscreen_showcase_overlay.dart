import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:window_manager/window_manager.dart';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_core/application/listen_along_controller.dart';
import 'package:ascent_core/application/lyrics_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/core/theme/dynamic_theme_provider.dart';
import 'package:ascent_core/presentation/playback_speed_button.dart';
import 'package:ascent_core/presentation/ui.dart';
import 'package:ascent_core/presentation/artists_text.dart';

import 'add_to_playlist_dialog.dart';
import 'track_context_menu.dart';
import 'word_synced_lyric_widget.dart';

/// Full-window "now playing" view: artwork and controls, with lyrics beside
/// them when the song has any. After a few seconds without mouse or keyboard
/// input the controls and cursor hide, leaving the artwork and song name.
class FullscreenShowcaseOverlay extends ConsumerStatefulWidget {
  final VoidCallback onClose;

  const FullscreenShowcaseOverlay({super.key, required this.onClose});

  @override
  ConsumerState<FullscreenShowcaseOverlay> createState() =>
      _FullscreenShowcaseOverlayState();
}

class _FullscreenShowcaseOverlayState
    extends ConsumerState<FullscreenShowcaseOverlay> {
  static const _idleAfter = Duration(seconds: 3);

  bool _idle = false;
  Timer? _idleTimer;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    _poke();
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    HardwareKeyboard.instance.removeHandler(_onKey);
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    _poke();
    return false; // only noticing input; shortcuts still work
  }

  /// Input happened: show the controls and restart the countdown.
  void _poke() {
    if (_idle) setState(() => _idle = false);
    _idleTimer?.cancel();
    _idleTimer = Timer(_idleAfter, () {
      if (mounted) setState(() => _idle = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final onClose = widget.onClose;
    final player = ref.watch(audioPlayerProvider);
    final theme = ref.watch(dynamicThemeProvider);
    final hasLyrics = ref.watch(
      lyricsControllerProvider.select((l) => l.hasLyrics),
    );
    final track = player.currentTrack;

    return MouseRegion(
      cursor: _idle ? SystemMouseCursors.none : MouseCursor.defer,
      onHover: (_) => _poke(),
      child: Listener(
        onPointerDown: (_) => _poke(),
        onPointerSignal: (_) => _poke(),
        child: Material(
          color: AppConstants.background,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _ArtworkBackdrop(
                artUrl: track?.artUrl,
                tint: theme.dominantColor,
              ),
              Column(
                children: [
                  SizedBox(
                    height: AppConstants.titleBarHeight + 8,
                    child: Row(
                      children: [
                        const SizedBox(width: 12),
                        AnimatedOpacity(
                          opacity: _idle ? 0 : 1,
                          duration: const Duration(milliseconds: 400),
                          child: IconAction(
                            icon: LucideIcons.chevronDown,
                            size: 22,
                            tooltip: 'Close (Esc)',
                            onPressed: onClose,
                          ),
                        ),
                        const Expanded(
                          child: DragToMoveArea(child: SizedBox.expand()),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: track == null
                        ? const EmptyState(
                            icon: LucideIcons.music,
                            title: 'Nothing playing',
                          )
                        : Padding(
                            padding: const EdgeInsets.fromLTRB(64, 0, 64, 48),
                            child: Row(
                              children: [
                                Expanded(
                                  flex: 5,
                                  child: Center(
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 440,
                                      ),
                                      child: NowPlayingColumn(
                                        accent: theme.accentColor,
                                        onClose: onClose,
                                        idle: _idle,
                                      ),
                                    ),
                                  ),
                                ),
                                if (hasLyrics) ...[
                                  const SizedBox(width: 64),
                                  const Expanded(
                                    flex: 6,
                                    child: WordSyncedLyricWidget(
                                      isFullscreenMode: true,
                                      fontSize: AppFont.display,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The album art, heavily blurred and darkened behind everything.
///
/// The blur is done once into a tiny image which is then stretched to fill
/// the screen, so drawing it costs almost nothing, even mid-animation.
class _ArtworkBackdrop extends StatefulWidget {
  final String? artUrl;
  final Color tint;

  const _ArtworkBackdrop({required this.artUrl, required this.tint});

  @override
  State<_ArtworkBackdrop> createState() => _ArtworkBackdropState();
}

class _ArtworkBackdropState extends State<_ArtworkBackdrop> {
  static const _size = 48;
  ui.Image? _blurred;
  String? _loadedUrl;
  ImageStream? _stream;
  ImageStreamListener? _listener;

  @override
  void initState() {
    super.initState();
    _load(widget.artUrl);
  }

  @override
  void didUpdateWidget(_ArtworkBackdrop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.artUrl != oldWidget.artUrl) _load(widget.artUrl);
  }

  void _load(String? url) {
    _stopListening();
    if (url == null || url.isEmpty) return;
    final stream = ResizeImage(
      CachedNetworkImageProvider(url),
      width: 96,
    ).resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener((info, _) async {
      final blurred = await _blur(
        info.image,
        letterboxed: isLetterboxedThumbnail(url),
      );
      info.dispose();
      if (!mounted || widget.artUrl != url) {
        blurred.dispose();
        return;
      }
      setState(() {
        _blurred = blurred;
        _loadedUrl = url;
      });
    }, onError: (_, _) {});
    stream.addListener(listener);
    _stream = stream;
    _listener = listener;
  }

  Future<ui.Image> _blur(ui.Image src, {required bool letterboxed}) {
    final w = src.width.toDouble(), h = src.height.toDouble();
    // Square crop from the centre; also trims YouTube thumbnails' black bars
    final side = letterboxed ? h * 3 / 4 : math.min(w, h);
    final srcRect = Rect.fromCenter(
      center: Offset(w / 2, h / 2),
      width: side,
      height: side,
    );
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(
      src,
      srcRect,
      Rect.fromLTWH(0, 0, _size.toDouble(), _size.toDouble()),
      Paint()
        ..filterQuality = FilterQuality.medium
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: 5,
          sigmaY: 5,
          tileMode: TileMode.mirror,
        ),
    );
    return recorder.endRecording().toImage(_size, _size);
  }

  void _stopListening() {
    if (_stream != null && _listener != null)
      _stream!.removeListener(_listener!);
    _stream = null;
    _listener = null;
  }

  @override
  void dispose() {
    _stopListening();
    // The image may still be on screen in the crossfade; let it be collected
    _blurred = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(
            color: Color.alphaBlend(
              widget.tint.withOpacity(0.3),
              AppConstants.background,
            ),
          ),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 900),
            child: _blurred == null
                ? const SizedBox.expand()
                : RawImage(
                    key: ValueKey(_loadedUrl),
                    image: _blurred,
                    fit: BoxFit.cover,
                    width: double.infinity,
                    height: double.infinity,
                    filterQuality: FilterQuality.medium,
                  ),
          ),
          // Scrim keeps text readable over bright covers
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withOpacity(0.45),
                  Colors.black.withOpacity(0.65),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class NowPlayingColumn extends ConsumerWidget {
  final Color accent;
  final VoidCallback onClose;

  /// No recent input: only the artwork and the centred song name show.
  final bool idle;

  const NowPlayingColumn({
    super.key,
    required this.accent,
    required this.onClose,
    required this.idle,
  });

  static const _fade = Duration(milliseconds: 450);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(audioPlayerProvider);
    final track = player.currentTrack!;
    final isLiked = ref.watch(
      libraryControllerProvider.select((s) => s.isTrackLiked(track)),
    );
    final guest = ref.watch(listenAlongProvider.select((s) => s.isGuest));
    final controller = ref.read(audioPlayerProvider.notifier);

    void showMenuAt(Offset position) => showTrackMenu(
      context: context,
      ref: ref,
      track: track,
      position: position,
      inList: false,
      onLeave: onClose,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final artSize = constraints.maxWidth.clamp(200.0, 440.0);
        return SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              GestureDetector(
                onSecondaryTapUp: (d) => showMenuAt(d.globalPosition),
                child: Artwork(url: track.artUrl, size: artSize, radius: 10),
              ),
              const SizedBox(height: 28),
              Row(
                children: [
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onSecondaryTapUp: (d) => showMenuAt(d.globalPosition),
                      child: Column(
                        crossAxisAlignment: idle
                            ? CrossAxisAlignment.center
                            : CrossAxisAlignment.start,
                        children: [
                          Text(
                            track.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: idle
                                ? TextAlign.center
                                : TextAlign.start,
                            style: const TextStyle(
                              fontSize: AppFont.headline,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.6,
                              color: AppConstants.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          ArtistsText(
                            track,
                            textAlign: idle
                                ? TextAlign.center
                                : TextAlign.start,
                            style: const TextStyle(
                              fontSize: AppFont.title,
                              color: AppConstants.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  AnimatedSize(
                    duration: _fade,
                    curve: Curves.easeOutCubic,
                    child: idle
                        ? const SizedBox.shrink()
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconAction(
                                icon: LucideIcons.heart,
                                size: 22,
                                tooltip: isLiked
                                    ? 'Remove from Liked songs'
                                    : 'Save to Liked songs',
                                color: isLiked ? AppConstants.liked : null,
                                onPressed: () => ref
                                    .read(libraryControllerProvider.notifier)
                                    .toggleLikeTrack(track),
                              ),
                              IconAction(
                                icon: LucideIcons.listPlus,
                                size: 22,
                                tooltip: 'Add to playlist',
                                onPressed: () =>
                                    AddToPlaylistDialog.show(context, track),
                              ),
                              Builder(
                                builder: (btnContext) => IconAction(
                                  icon: LucideIcons.ellipsis,
                                  size: 22,
                                  tooltip: 'More',
                                  onPressed: () {
                                    final box =
                                        btnContext.findRenderObject()
                                            as RenderBox;
                                    showMenuAt(
                                      box.localToGlobal(
                                        box.size.bottomLeft(Offset.zero),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ),
                  ),
                ],
              ),
              AnimatedSize(
                duration: _fade,
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: AnimatedOpacity(
                  opacity: idle ? 0 : 1,
                  duration: _fade,
                  child: idle
                      ? const SizedBox(width: double.infinity)
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const SizedBox(height: 20),
                            SeekBar(
                              position: player.position,
                              duration: player.duration,
                              buffered: player.buffered,
                              color: accent,
                              onSeek: controller.seek,
                            ),
                            const SizedBox(height: 12),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                IconAction(
                                  icon: LucideIcons.shuffle,
                                  size: 19,
                                  active: player.isShuffle,
                                  activeColor: accent,
                                  onPressed: controller.toggleShuffle,
                                ),
                                const SizedBox(width: 16),
                                IconAction(
                                  icon: LucideIcons.skipBack,
                                  size: 26,
                                  onPressed: controller.previous,
                                ),
                                const SizedBox(width: 16),
                                PlayButton(
                                  isPlaying: player.isPlaying,
                                  isLoading: player.isBuffering,
                                  size: 60,
                                  onPressed: controller.togglePlayPause,
                                ),
                                const SizedBox(width: 16),
                                IconAction(
                                  icon: LucideIcons.skipForward,
                                  size: 26,
                                  onPressed: controller.next,
                                ),
                                const SizedBox(width: 16),
                                IconAction(
                                  icon:
                                      player.repeatMode ==
                                          PlaybackRepeatMode.one
                                      ? LucideIcons.repeat1
                                      : LucideIcons.repeat,
                                  size: 19,
                                  active:
                                      player.repeatMode !=
                                      PlaybackRepeatMode.off,
                                  activeColor: accent,
                                  onPressed:
                                      controller.togglePlaybackRepeatMode,
                                ),
                                const SizedBox(width: 16),
                                if (!guest)
                                  PlaybackSpeedButton(
                                    speed: player.speed,
                                    onChanged: controller.setSpeed,
                                    preservePitch: player.preservePitch,
                                    onPreservePitchChanged:
                                        controller.setPreservePitch,
                                  ),
                              ],
                            ),
                          ],
                        ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
