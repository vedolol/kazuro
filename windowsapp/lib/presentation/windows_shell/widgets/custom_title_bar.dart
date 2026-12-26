import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:window_manager/window_manager.dart';

import 'package:ascent_core/application/appearance_controller.dart';
import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_core/application/lyrics_search_controller.dart';

import '../../../application/navigation_controller.dart';

import 'package:ascent_core/application/song_link_handler.dart';
import 'package:ascent_core/core/utils/share_links.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/presentation/kazuro_ui.dart';
import 'package:ascent_core/presentation/ui.dart';

import 'settings_dialog.dart';

class CustomTitleBar extends ConsumerStatefulWidget {
  final FocusNode? searchFocusNode;

  const CustomTitleBar({super.key, this.searchFocusNode});

  @override
  ConsumerState<CustomTitleBar> createState() => _CustomTitleBarState();
}

class _CustomTitleBarState extends ConsumerState<CustomTitleBar>
    with WindowListener {
  bool _isMaximized = false;
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    windowManager.isMaximized().then((max) {
      if (mounted) setState(() => _isMaximized = max);
    });
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  void onWindowMaximize() => setState(() => _isMaximized = true);

  @override
  void onWindowUnmaximize() => setState(() => _isMaximized = false);

  @override
  Widget build(BuildContext context) {
    // Searches started elsewhere (e.g. "Go to artist") show up in the box
    ref.listen<String>(libraryControllerProvider.select((s) => s.searchQuery), (
      _,
      query,
    ) {
      if (query != _searchCtrl.text.trim()) {
        _searchCtrl.text = query;
        setState(() {});
      }
    });

    final legacy = ref.watch(
      appearanceSettingsProvider.select((a) => a.legacyUi),
    );
    final history = ref.watch(navigationProvider);
    if (legacy) {
      return AppearanceSurface(
        color: AppConstants.surface,
        opacityScale: 0.75,
        radiusScale: 0,
        blurEnabled: false,
        child: SizedBox(
          height: AppConstants.titleBarHeight,
          child: Row(
            children: [
              SizedBox(
                width: AppConstants.sidebarWidth,
                child: Row(
                  children: [
                    const Expanded(
                      child: DragToMoveArea(
                        child: Padding(
                          padding: EdgeInsets.only(left: 20),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              AppConstants.appName,
                              style: TextStyle(
                                fontSize: AppFont.caption,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.2,
                                color: AppConstants.textSecondary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    _NavButton(
                      icon: LucideIcons.chevronLeft,
                      tooltip: 'Back (Alt + ←)',
                      enabled: history.canGoBack,
                      onTap: ref.read(navigationProvider.notifier).goBack,
                    ),
                    _NavButton(
                      icon: LucideIcons.chevronRight,
                      tooltip: 'Forward (Alt + →)',
                      enabled: history.canGoForward,
                      onTap: ref.read(navigationProvider.notifier).goForward,
                    ),
                    const SizedBox(width: 4),
                  ],
                ),
              ),
              const Expanded(child: DragToMoveArea(child: SizedBox.expand())),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: SizedBox(
                  width: 380,
                  child: _buildSearchField(legacy: true),
                ),
              ),
              const Expanded(child: DragToMoveArea(child: SizedBox.expand())),
              WindowCaptionButton(
                icon: LucideIcons.minus,
                onTap: () => windowManager.minimize(),
              ),
              WindowCaptionButton(
                icon: _isMaximized ? LucideIcons.copy : LucideIcons.square,
                iconSize: 11,
                onTap: () async {
                  if (await windowManager.isMaximized()) {
                    await windowManager.unmaximize();
                  } else {
                    await windowManager.maximize();
                  }
                },
              ),
              WindowCaptionButton(
                icon: LucideIcons.x,
                isClose: true,
                onTap: () => windowManager.close(),
              ),
            ],
          ),
        ),
      );
    }

    final view = ref.watch(
      libraryControllerProvider.select((s) => s.activeView),
    );
    final nav = ref.read(libraryControllerProvider.notifier);
    final narrow = MediaQuery.sizeOf(context).width < 1240;
    // Room the side controls leave for the centred tabs
    final tabsWidth = narrow ? 180.0 : 420.0;
    return SizedBox(
      height: AppConstants.titleBarHeight,
      // The tabs sit in a Stack so they're centred on the window itself,
      // whatever the two sides hold
      child: Stack(
        alignment: Alignment.center,
        children: [
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    const SizedBox(width: 18),
                    const DragToMoveArea(child: KazuroWordmark(size: 26)),
                    const SizedBox(width: 18),
                    _NavButton(
                      icon: LucideIcons.chevronLeft,
                      tooltip: 'Back (Alt + ←)',
                      enabled: history.canGoBack,
                      onTap: ref.read(navigationProvider.notifier).goBack,
                    ),
                    _NavButton(
                      icon: LucideIcons.chevronRight,
                      tooltip: 'Forward (Alt + →)',
                      enabled: history.canGoForward,
                      onTap: ref.read(navigationProvider.notifier).goForward,
                    ),
                    const Expanded(
                      child: DragToMoveArea(child: SizedBox.expand()),
                    ),
                  ],
                ),
              ),
              SizedBox(width: tabsWidth),
              Expanded(
                child: Row(
                  children: [
                    const Expanded(
                      child: DragToMoveArea(child: SizedBox.expand()),
                    ),
                    Flexible(
                      flex: 8,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 280),
                        child: _buildSearchField(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _NavButton(
                      icon: LucideIcons.settings,
                      tooltip: 'Settings',
                      enabled: true,
                      size: 34,
                      onTap: () => SettingsDialog.show(context),
                    ),
                    const SizedBox(width: 10),
                    WindowCaptionButton(
                      icon: LucideIcons.minus,
                      onTap: () => windowManager.minimize(),
                    ),
                    WindowCaptionButton(
                      icon: _isMaximized
                          ? LucideIcons.copy
                          : LucideIcons.square,
                      iconSize: 11,
                      onTap: () async {
                        if (await windowManager.isMaximized()) {
                          await windowManager.unmaximize();
                        } else {
                          await windowManager.maximize();
                        }
                      },
                    ),
                    WindowCaptionButton(
                      icon: LucideIcons.x,
                      isClose: true,
                      onTap: () => windowManager.close(),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.25),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: AppConstants.glassBorder),
            ),
            child: PillTabs<AppTab>(
              compact: true,
              iconsOnly: narrow,
              tabs: const [
                PillTab(AppTab.home, 'Home', icon: LucideIcons.house),
                PillTab(AppTab.explore, 'Explore', icon: LucideIcons.compass),
                PillTab(
                  AppTab.library,
                  'Library',
                  icon: LucideIcons.libraryBig,
                ),
                PillTab(AppTab.lyrics, 'Lyrics', icon: LucideIcons.micVocal),
              ],
              selected: tabOf(view),
              onSelect: (tab) => nav.navigateTo(tab.view),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchField({bool legacy = false}) {
    final lyricsMode = ref.watch(lyricsSearchModeProvider);
    return Container(
      height: legacy ? 32 : 38,
      decoration: BoxDecoration(
        color: legacy
            ? Colors.white.withOpacity(0.08)
            : Colors.black.withOpacity(0.25),
        borderRadius: BorderRadius.circular(999),
        border: legacy ? null : Border.all(color: AppConstants.glassBorder),
      ),
      child: Row(
        children: [
          const SizedBox(width: 14),
          const Icon(
            LucideIcons.search,
            size: 15,
            color: AppConstants.textTertiary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _searchCtrl,
              focusNode: widget.searchFocusNode,
              style: const TextStyle(
                fontSize: AppFont.caption,
                color: AppConstants.textPrimary,
              ),
              decoration: InputDecoration(
                border: InputBorder.none,
                isDense: true,
                contentPadding: const EdgeInsets.only(bottom: 1),
                hintText: lyricsMode
                    ? 'Search lyrics'
                    : (legacy
                          ? 'Search songs and artists'
                          : 'Search  ·  Ctrl K'),
                hintStyle: const TextStyle(
                  fontSize: AppFont.caption,
                  color: AppConstants.textTertiary,
                ),
              ),
              onChanged: (val) {
                // A pasted song link plays the song instead of searching
                if (parseSongLink(val) != null ||
                    parsePlaylistLink(val) != null) {
                  ref.read(songLinkHandlerProvider).open(val);
                  _searchCtrl.clear();
                  setState(() {});
                  return;
                }
                setState(() {});
                ref.read(libraryControllerProvider.notifier).performSearch(val);
                if (ref.read(libraryControllerProvider).activeView !=
                    ActiveView.search) {
                  ref
                      .read(libraryControllerProvider.notifier)
                      .navigateTo(ActiveView.search);
                }
              },
            ),
          ),
          if (_searchCtrl.text.isNotEmpty)
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: () {
                  _searchCtrl.clear();
                  setState(() {});
                  ref
                      .read(libraryControllerProvider.notifier)
                      .performSearch('');
                },
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10),
                  child: Icon(
                    LucideIcons.x,
                    size: 14,
                    color: AppConstants.textTertiary,
                  ),
                ),
              ),
            )
          else
            const SizedBox(width: 12),
        ],
      ),
    );
  }
}

/// The four top tabs. Every page belongs to one of them (artist and album
/// pages to none).
enum AppTab {
  home(ActiveView.home),
  explore(ActiveView.search),
  library(ActiveView.library),
  lyrics(ActiveView.lyrics);

  final ActiveView view;
  const AppTab(this.view);
}

AppTab? tabOf(ActiveView view) => switch (view) {
  ActiveView.home => AppTab.home,
  ActiveView.search || ActiveView.tasteLab => AppTab.explore,
  ActiveView.library ||
  ActiveView.liked ||
  ActiveView.playlistDetail ||
  ActiveView.following ||
  ActiveView.downloads ||
  ActiveView.localFolders ||
  ActiveView.hidden => AppTab.library,
  ActiveView.lyrics => AppTab.lyrics,
  ActiveView.artist || ActiveView.album => null,
};

class WindowCaptionButton extends StatefulWidget {
  final IconData icon;
  final double iconSize;
  final bool isClose;
  final VoidCallback onTap;

  const WindowCaptionButton({
    super.key,
    required this.icon,
    this.iconSize = 13,
    this.isClose = false,
    required this.onTap,
  });

  @override
  State<WindowCaptionButton> createState() => _WindowCaptionButtonState();
}

class _WindowCaptionButtonState extends State<WindowCaptionButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final bg = _isHovered
        ? (widget.isClose
              ? const Color(0xFFE81123)
              : Colors.white.withOpacity(0.08))
        : Colors.transparent;
    final fg = _isHovered
        ? AppConstants.textPrimary
        : AppConstants.textSecondary;

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          width: 46,
          height: AppConstants.titleBarHeight,
          alignment: Alignment.center,
          color: bg,
          child: Icon(widget.icon, size: widget.iconSize, color: fg),
        ),
      ),
    );
  }
}

/// Back / forward arrow in the title bar; dimmed when there's nowhere to go.
class _NavButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final bool enabled;
  final VoidCallback onTap;
  final double size;

  const _NavButton({
    required this.icon,
    required this.tooltip,
    required this.enabled,
    required this.onTap,
    this.size = 30,
  });

  @override
  State<_NavButton> createState() => _NavButtonState();
}

class _NavButtonState extends State<_NavButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 600),
      child: MouseRegion(
        cursor: widget.enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.enabled ? widget.onTap : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: widget.enabled && _hovered
                  ? AppConstants.glassStrong
                  : (widget.size > 30
                        ? Colors.black.withOpacity(0.25)
                        : Colors.transparent),
              border: widget.size > 30
                  ? Border.all(color: AppConstants.glassBorder)
                  : null,
            ),
            child: Icon(
              widget.icon,
              size: widget.size > 30 ? 16 : 18,
              color: widget.enabled
                  ? AppConstants.textPrimary
                  : AppConstants.textTertiary.withOpacity(0.5),
            ),
          ),
        ),
      ),
    );
  }
}
