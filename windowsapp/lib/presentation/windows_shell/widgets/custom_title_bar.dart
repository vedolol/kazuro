import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:window_manager/window_manager.dart';

import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_core/application/lyrics_search_controller.dart';

import '../../../application/navigation_controller.dart';

import 'package:ascent_core/application/song_link_handler.dart';
import 'package:ascent_core/core/utils/share_links.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/presentation/ui.dart';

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

    final history = ref.watch(navigationProvider);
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
                  const SizedBox(width: 6),
                ],
              ),
            ),
            const Expanded(child: DragToMoveArea(child: SizedBox.expand())),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: _buildSearchField(),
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

  Widget _buildSearchField() {
    final lyricsMode = ref.watch(lyricsSearchModeProvider);
    return Container(
      height: 30,
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.06),
        borderRadius: BorderRadius.circular(15),
      ),
      child: Row(
        children: [
          const SizedBox(width: 12),
          const Icon(
            LucideIcons.search,
            size: 14,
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
                    ? 'Search lyrics, e.g. "I will always love you"'
                    : 'Search songs and artists',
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

  const _NavButton({
    required this.icon,
    required this.tooltip,
    required this.enabled,
    required this.onTap,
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
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: widget.enabled && _hovered
                  ? Colors.white.withOpacity(0.08)
                  : Colors.transparent,
            ),
            child: Icon(
              widget.icon,
              size: 17,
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
