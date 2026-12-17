import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_core/application/lyrics_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/core/theme/dynamic_theme_provider.dart';
import 'package:ascent_core/presentation/ui.dart';
import 'package:ascent_core/presentation/artists_text.dart';

@immutable
class MiniPlayerState {
  final bool active;

  /// Stays above other windows (on by default; the pin turns it off).
  final bool onTop;

  const MiniPlayerState({this.active = false, this.onTop = true});
}

/// Whether the window is the small player.
final miniPlayerProvider =
    StateNotifierProvider<MiniPlayerController, MiniPlayerState>(
      (ref) => MiniPlayerController(),
    );

/// Turns the app's window into a small square player in the corner of the
/// screen it's on (resizable, always on top), and puts it back exactly as
/// it was.
class MiniPlayerController extends StateNotifier<MiniPlayerState> {
  MiniPlayerController() : super(const MiniPlayerState());

  static const size = Size(320, 320);
  static const minSize = Size(220, 220);
  static const maxSize = Size(640, 640);
  static const _margin = 16.0;

  Rect? _savedBounds;
  bool _wasMaximized = false;
  bool _busy = false;

  Future<void> toggle() => state.active ? exit() : enter();

  Future<void> enter() async {
    if (state.active || _busy || !Platform.isWindows) return;
    _busy = true;
    try {
      _wasMaximized = await windowManager.isMaximized();
      if (_wasMaximized) await windowManager.unmaximize();
      if (await windowManager.isFullScreen()) {
        await windowManager.setFullScreen(false);
      }
      _savedBounds = await windowManager.getBounds();
      // Switch the UI first so the full layout never gets squashed
      state = MiniPlayerState(active: true, onTop: state.onTop);
      await windowManager.setMinimumSize(minSize);
      await windowManager.setMaximumSize(maxSize);
      await windowManager.setAlwaysOnTop(state.onTop);
      await windowManager.setBounds(
        null,
        position: await _cornerPosition(_savedBounds!),
        size: size,
      );
      await windowManager.setAspectRatio(1);
    } catch (e) {
      debugPrint('[MiniPlayer] Could not enter: $e');
      await exit();
    } finally {
      _busy = false;
    }
  }

  Future<void> exit() async {
    _busy = true;
    try {
      await windowManager.setAspectRatio(0);
      await windowManager.setAlwaysOnTop(false);
      await windowManager.setMaximumSize(const Size(100000, 100000));
      await windowManager.setMinimumSize(
        const Size(AppConstants.minWindowWidth, AppConstants.minWindowHeight),
      );
      final bounds = _savedBounds;
      if (bounds != null) await windowManager.setBounds(bounds);
      if (_wasMaximized) await windowManager.maximize();
    } catch (e) {
      debugPrint('[MiniPlayer] Could not exit: $e');
    } finally {
      state = MiniPlayerState(onTop: state.onTop);
      _busy = false;
    }
  }

  Future<void> toggleOnTop() async {
    final onTop = !state.onTop;
    state = MiniPlayerState(active: state.active, onTop: onTop);
    if (state.active) await windowManager.setAlwaysOnTop(onTop);
  }

  /// Bottom-right corner of the work area (above the taskbar) of the
  /// display the window is on. Each display's numbers are in its own
  /// scaling, as are the window's on the display it's on, so the display is
  /// matched by both position and scale; falls back to the primary display.
  Future<Offset> _cornerPosition(Rect window) async {
    try {
      final displays = await screenRetriever.getAllDisplays();
      final dpr = windowManager.getDevicePixelRatio();
      final center = window.center;
      Display? match;
      for (final d in displays) {
        final pos = d.visiblePosition ?? Offset.zero;
        final area = pos & (d.visibleSize ?? d.size);
        final sameScale = ((d.scaleFactor ?? 1) - dpr).abs() < 0.01;
        if (area.contains(center) && sameScale) {
          match = d;
          break;
        }
      }
      match ??= await screenRetriever.getPrimaryDisplay();
      final pos = match.visiblePosition ?? Offset.zero;
      final area = match.visibleSize ?? match.size;
      return Offset(
        pos.dx + area.width - size.width - _margin,
        pos.dy + area.height - size.height - _margin,
      );
    } catch (_) {
      return window.topLeft;
    }
  }
}

/// The small player: the cover fills the window with the song (and the
/// line being sung) over it. Hovering shows the controls; the mouse wheel
/// changes the volume; drag anywhere to move it, drag an edge to resize.
class MiniPlayerView extends ConsumerStatefulWidget {
  const MiniPlayerView({super.key});

  @override
  ConsumerState<MiniPlayerView> createState() => _MiniPlayerViewState();
}

class _MiniPlayerViewState extends ConsumerState<MiniPlayerView> {
  bool _hovered = false;
  bool _showVolume = false;
  Timer? _volumeTimer;
  final _focus = FocusNode();

  @override
  void dispose() {
    _volumeTimer?.cancel();
    _focus.dispose();
    super.dispose();
  }

  void _onWheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final player = ref.read(audioPlayerProvider);
    final step = event.scrollDelta.dy < 0 ? 0.05 : -0.05;
    ref
        .read(audioPlayerProvider.notifier)
        .setVolume((player.volume + step).clamp(0.0, 1.0));
    setState(() => _showVolume = true);
    _volumeTimer?.cancel();
    _volumeTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _showVolume = false);
    });
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final controller = ref.read(audioPlayerProvider.notifier);
    if (event.logicalKey == LogicalKeyboardKey.space) {
      controller.togglePlayPause();
    } else if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      controller.next();
    } else if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      controller.previous();
    } else if (event.logicalKey == LogicalKeyboardKey.escape) {
      ref.read(miniPlayerProvider.notifier).exit();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final player = ref.watch(audioPlayerProvider);
    final controller = ref.read(audioPlayerProvider.notifier);
    final mini = ref.watch(miniPlayerProvider);
    final theme = ref.watch(dynamicThemeProvider);
    final track = player.currentTrack;
    final isLiked =
        track != null &&
        ref.watch(
          libraryControllerProvider.select((s) => s.isTrackLiked(track)),
        );
    final lyrics = ref.watch(lyricsControllerProvider);
    String? line;
    if (lyrics.hasLyrics && lyrics.document.isSynced) {
      final i = lyrics.getActiveLineIndex(player.position);
      if (i >= 0) line = lyrics.document.lines[i].rawText.trim();
    }
    const fade = Duration(milliseconds: 220);

    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Listener(
        onPointerSignal: _onWheel,
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: Material(
            color: AppConstants.background,
            child: LayoutBuilder(
              builder: (context, box) {
                final side = box.biggest.shortestSide;
                final big = side > 380;
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    // Cover, and the drag-to-move surface
                    DragToMoveArea(
                      child: track?.artUrl == null
                          ? ColoredBox(
                              color: Color.alphaBlend(
                                theme.dominantColor.withOpacity(0.4),
                                AppConstants.surface,
                              ),
                              child: const Icon(
                                LucideIcons.music,
                                size: 64,
                                color: AppConstants.textTertiary,
                              ),
                            )
                          : Artwork(url: track!.artUrl, size: side, radius: 0),
                    ),
                    // Shade for legibility: light at rest, darker on hover
                    IgnorePointer(
                      child: AnimatedContainer(
                        duration: fade,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            stops: const [0, 0.45, 1],
                            colors: _hovered
                                ? [
                                    Colors.black.withOpacity(0.55),
                                    Colors.black.withOpacity(0.45),
                                    Colors.black.withOpacity(0.85),
                                  ]
                                : [
                                    Colors.transparent,
                                    Colors.transparent,
                                    Colors.black.withOpacity(0.8),
                                  ],
                          ),
                        ),
                      ),
                    ),
                    // Song name, and the line being sung
                    Positioned(
                      left: 14,
                      right: 14,
                      bottom: _hovered ? 46 : 14,
                      child: IgnorePointer(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (line != null && line.isNotEmpty && !_hovered)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 300),
                                  child: Text(
                                    line,
                                    key: ValueKey(line),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: big
                                          ? AppFont.heading
                                          : AppFont.bodyLarge,
                                      height: 1.25,
                                      fontWeight: FontWeight.w800,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                            Text(
                              track?.title ?? 'Nothing playing',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: big ? AppFont.title : AppFont.body,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                            if (track != null)
                              ArtistsText(
                                track,
                                style: TextStyle(
                                  fontSize: big ? AppFont.body : AppFont.small,
                                  color: Colors.white.withOpacity(0.75),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    // Thin progress line at rest
                    if (!_hovered)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: LinearProgressIndicator(
                          value: player.progress,
                          minHeight: 3,
                          color: theme.accentColor,
                          backgroundColor: Colors.white.withOpacity(0.12),
                        ),
                      ),
                    // Controls on hover
                    IgnorePointer(
                      ignoring: !_hovered,
                      child: AnimatedOpacity(
                        opacity: _hovered ? 1 : 0,
                        duration: fade,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Positioned(
                              top: 6,
                              left: 6,
                              right: 6,
                              child: Row(
                                children: [
                                  _Round(
                                    icon: LucideIcons.heart,
                                    tooltip: isLiked
                                        ? 'Remove from Liked songs'
                                        : 'Save to Liked songs',
                                    color: isLiked ? AppConstants.liked : null,
                                    onTap: track == null
                                        ? null
                                        : () => ref
                                              .read(
                                                libraryControllerProvider
                                                    .notifier,
                                              )
                                              .toggleLikeTrack(track),
                                  ),
                                  const Spacer(),
                                  _Round(
                                    icon: mini.onTop
                                        ? LucideIcons.pin
                                        : LucideIcons.pinOff,
                                    tooltip: mini.onTop
                                        ? 'Staying on top · click to unpin'
                                        : 'Keep on top of other windows',
                                    active: mini.onTop,
                                    onTap: () => ref
                                        .read(miniPlayerProvider.notifier)
                                        .toggleOnTop(),
                                  ),
                                  _Round(
                                    icon: LucideIcons.maximize2,
                                    tooltip: 'Back to the full window (Esc)',
                                    onTap: () => ref
                                        .read(miniPlayerProvider.notifier)
                                        .exit(),
                                  ),
                                ],
                              ),
                            ),
                            Center(
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  _Round(
                                    icon: LucideIcons.skipBack,
                                    size: big ? 26 : 22,
                                    onTap: controller.previous,
                                  ),
                                  SizedBox(width: big ? 18 : 10),
                                  PlayButton(
                                    isPlaying: player.isPlaying,
                                    isLoading: player.isBuffering,
                                    size: big ? 64 : 52,
                                    onPressed: controller.togglePlayPause,
                                  ),
                                  SizedBox(width: big ? 18 : 10),
                                  _Round(
                                    icon: LucideIcons.skipForward,
                                    size: big ? 26 : 22,
                                    onTap: controller.next,
                                  ),
                                ],
                              ),
                            ),
                            Positioned(
                              left: 12,
                              right: 12,
                              bottom: 6,
                              child: SeekBar(
                                position: player.position,
                                duration: player.duration,
                                buffered: player.buffered,
                                color: Colors.white,
                                onSeek: controller.seek,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    // Volume while the wheel turns
                    IgnorePointer(
                      child: AnimatedOpacity(
                        opacity: _showVolume ? 1 : 0,
                        duration: const Duration(milliseconds: 150),
                        child: Align(
                          alignment: const Alignment(0, -0.55),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withOpacity(0.7),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  player.volume == 0
                                      ? LucideIcons.volumeX
                                      : LucideIcons.volume2,
                                  size: 14,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '${(player.volume * 100).round()}%',
                                  style: const TextStyle(
                                    fontSize: AppFont.caption,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Icon button with a soft round backdrop, for use over artwork.
class _Round extends StatefulWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final double size;
  final Color? color;
  final bool active;

  const _Round({
    required this.icon,
    required this.onTap,
    this.tooltip,
    this.size = 16,
    this.color,
    this.active = false,
  });

  @override
  State<_Round> createState() => _RoundState();
}

class _RoundState extends State<_Round> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    Widget button = MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: EdgeInsets.all(widget.size * 0.45),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withOpacity(
              _hovered ? 0.22 : (widget.active ? 0.16 : 0.08),
            ),
          ),
          child: Icon(
            widget.icon,
            size: widget.size,
            color: widget.color ?? Colors.white,
          ),
        ),
      ),
    );
    if (widget.tooltip != null) {
      button = Tooltip(
        message: widget.tooltip!,
        waitDuration: const Duration(milliseconds: 600),
        child: button,
      );
    }
    return Padding(padding: const EdgeInsets.all(2), child: button);
  }
}
