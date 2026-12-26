import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/application/appearance_controller.dart';
import 'package:ascent_core/application/connect_controller.dart';

import '../../application/discord_presence_controller.dart';
import '../../application/voice_commands_controller.dart';
import '../../application/navigation_controller.dart';

import 'package:ascent_core/application/sync_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/core/theme/dynamic_theme_provider.dart';
import 'package:ascent_core/presentation/continue_banner.dart';
import 'package:ascent_core/presentation/listen_along_ui.dart';
import 'package:ascent_core/presentation/ui.dart';

import 'widgets/bottom_player_deck.dart';
import 'widgets/center_stage_view.dart';
import 'widgets/custom_title_bar.dart';
import 'widgets/download_dialog.dart';
import 'widgets/mini_player.dart';
import 'widgets/fullscreen_showcase_overlay.dart';
import 'widgets/left_nav_sidebar.dart';
import 'widgets/right_lyrics_queue_pane.dart';

class AscentDesktopScaffold extends ConsumerStatefulWidget {
  const AscentDesktopScaffold({super.key});

  @override
  ConsumerState<AscentDesktopScaffold> createState() =>
      _AscentDesktopScaffoldState();
}

class _AscentDesktopScaffoldState extends ConsumerState<AscentDesktopScaffold> {
  bool _isFullscreen = false;
  bool _isRightPaneOpen = false;
  final FocusNode _searchFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _isRightPaneOpen = ref.read(appearanceSettingsProvider).legacyUi;
    // Start phone sync and the Discord status with the app
    ref.read(syncControllerProvider);
    ref.read(connectControllerProvider);
    ref.read(discordPresenceProvider);
    ref.read(voiceCommandsProvider);
    ref.read(navigationProvider);
  }

  void _toggleFullscreen() {
    setState(() => _isFullscreen = !_isFullscreen);
  }

  void _toggleRightPane() {
    setState(() => _isRightPaneOpen = !_isRightPaneOpen);
  }

  @override
  void dispose() {
    _searchFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(
      appearanceSettingsProvider.select((a) => a.legacyUi),
      (prev, next) {
        if (prev != next && mounted) {
          setState(() => _isRightPaneOpen = next);
        }
      },
    );
    final appearance = ref.watch(appearanceSettingsProvider);
    final legacy = appearance.legacyUi;
    final theme = legacy ? ref.watch(dynamicThemeProvider) : null;
    if (ref.watch(miniPlayerProvider.select((m) => m.active))) {
      return const MiniPlayerView();
    }

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(
          LogicalKeyboardKey.arrowRight,
          control: true,
        ): () {
          ref.read(audioPlayerProvider.notifier).next();
        },
        const SingleActivator(LogicalKeyboardKey.arrowLeft, control: true): () {
          ref.read(audioPlayerProvider.notifier).previous();
        },
        const SingleActivator(LogicalKeyboardKey.arrowUp, control: true): () {
          final cur = ref.read(audioPlayerProvider).volume;
          ref
              .read(audioPlayerProvider.notifier)
              .setVolume((cur + 0.05).clamp(0.0, 1.0));
        },
        const SingleActivator(LogicalKeyboardKey.arrowDown, control: true): () {
          final cur = ref.read(audioPlayerProvider).volume;
          ref
              .read(audioPlayerProvider.notifier)
              .setVolume((cur - 0.05).clamp(0.0, 1.0));
        },
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () {
          _searchFocusNode.requestFocus();
        },
        const SingleActivator(LogicalKeyboardKey.f11): _toggleFullscreen,
        const SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true): () =>
            ref.read(navigationProvider.notifier).goBack(),
        const SingleActivator(LogicalKeyboardKey.arrowRight, alt: true): () =>
            ref.read(navigationProvider.notifier).goForward(),
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_isFullscreen) {
            setState(() => _isFullscreen = false);
          }
        },
      },
      child: Focus(
        autofocus: true,
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent &&
              event.logicalKey == LogicalKeyboardKey.space) {
            final primaryFocus = FocusManager.instance.primaryFocus;
            final isEditable =
                primaryFocus != null &&
                (primaryFocus.context?.widget is EditableText ||
                    primaryFocus.context
                            ?.findAncestorWidgetOfExactType<EditableText>() !=
                        null);
            if (isEditable) {
              // Allow space to be typed into text fields
              return KeyEventResult.ignored;
            }
            ref.read(audioPlayerProvider.notifier).togglePlayPause();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        // The mouse's side buttons go back and forward
        child: Listener(
          onPointerDown: (event) {
            if (event.buttons & kBackMouseButton != 0) {
              ref.read(navigationProvider.notifier).goBack();
            } else if (event.buttons & kForwardMouseButton != 0) {
              ref.read(navigationProvider.notifier).goForward();
            }
          },
          child: DownloadNotifier(
            child: Scaffold(
              backgroundColor: Colors.transparent,
              body: Stack(
                children: [
                  Column(
                    children: [
                      CustomTitleBar(searchFocusNode: _searchFocusNode),
                      const ContinueBanner(),
                      const ListenAlongBanner(),
                      if (legacy && appearance.playerPosition == DockPosition.top)
                        BottomPlayerDeck(
                          onToggleFullscreen: _toggleFullscreen,
                          onToggleRightPane: _toggleRightPane,
                          isRightPaneOpen: _isRightPaneOpen,
                        ),
                      Expanded(
                        child: legacy
                            ? Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: Row(
                                  children: [
                                    if (appearance.navigationPosition ==
                                        NavigationPosition.leading)
                                      const LeftNavSidebar(),
                                    Expanded(
                                      child: _ContentSurface(
                                        tint: theme!.dominantColor,
                                        child: const CenterStageView(),
                                      ),
                                    ),
                                    if (_isRightPaneOpen) ...[
                                      const SizedBox(width: 8),
                                      RightLyricsQueuePane(
                                        onClose: _toggleRightPane,
                                      ),
                                    ],
                                    if (appearance.navigationPosition ==
                                        NavigationPosition.trailing)
                                      const LeftNavSidebar(),
                                  ],
                                ),
                              )
                            : Row(
                                children: [
                                  const Expanded(child: CenterStageView()),
                                  if (_isRightPaneOpen)
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        0,
                                        4,
                                        16,
                                        14,
                                      ),
                                      child: RightLyricsQueuePane(
                                        onClose: _toggleRightPane,
                                      ),
                                    ),
                                ],
                              ),
                      ),
                      if (!legacy ||
                          appearance.playerPosition == DockPosition.bottom)
                        BottomPlayerDeck(
                          onToggleFullscreen: _toggleFullscreen,
                          onToggleRightPane: _toggleRightPane,
                          isRightPaneOpen: _isRightPaneOpen,
                        ),
                    ],
                  ),
                  Positioned.fill(
                    child: AnimatedSwitcher(
                      duration: appearance.motion(
                        const Duration(milliseconds: 520),
                      ),
                      reverseDuration: appearance.motion(
                        const Duration(milliseconds: 380),
                      ),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      // Slide + fade only, over a cached layer: both are pure
                      // compositing, so the transition stays smooth
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: Tween(
                            begin: const Offset(0, 0.04),
                            end: Offset.zero,
                          ).animate(animation),
                          child: RepaintBoundary(child: child),
                        ),
                      ),
                      child: _isFullscreen
                          ? FullscreenShowcaseOverlay(
                              key: const ValueKey('fullscreen'),
                              onClose: _toggleFullscreen,
                            )
                          : const SizedBox.shrink(key: ValueKey('none')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Legacy main content area: a rounded panel with a faint wash of the artwork color.
class _ContentSurface extends ConsumerWidget {
  final Color tint;
  final Widget child;

  const _ContentSurface({required this.tint, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final base = Color.alphaBlend(
      toneDown(tint).withOpacity(0.22),
      AppConstants.surface,
    );
    return AppearanceSurface(
      color: base,
      opacityScale: 0.9,
      blurEnabled: false,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0.0, 0.45],
            colors: [toneDown(tint).withOpacity(0.28), Colors.transparent],
          ),
        ),
        child: child,
      ),
    );
  }
}
