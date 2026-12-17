import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/application/appearance_controller.dart';
import 'package:ascent_core/presentation/continue_banner.dart';
import 'package:ascent_core/presentation/listen_along_ui.dart';
import 'package:ascent_core/presentation/ui.dart';

import 'pages/home_page.dart';
import 'pages/library_page.dart';
import 'pages/search_page.dart';
import 'shell_state.dart';
import 'widgets/mini_player.dart';

/// Home / Search / Library tabs with the mini player above the bottom
/// navigation. Each tab keeps its own page history. Pages scroll under the
/// bottom area, which fades in above the mini player.
class AppShell extends ConsumerWidget {
  const AppShell({super.key});

  static Widget _rootPage(ShellTab tab) => switch (tab) {
    ShellTab.home => const HomePage(),
    ShellTab.search => const SearchPage(),
    ShellTab.library => const LibraryPage(),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = ref.watch(shellTabProvider);
    final tabNavigator = tabNavigatorKeys[tab]!;
    final appearance = ref.watch(appearanceSettingsProvider);

    final pages = IndexedStack(
      index: tab.index,
      children: [
        for (final t in ShellTab.values)
          Navigator(
            key: tabNavigatorKeys[t],
            onGenerateRoute: (_) =>
                MaterialPageRoute(builder: (_) => _rootPage(t)),
          ),
      ],
    );
    final controls = _ShellControls(
      current: tab,
      onSelect: (t) {
        if (t == tab) {
          tabNavigatorKeys[t]!.currentState?.popUntil((r) => r.isFirst);
        } else {
          ref.read(shellTabProvider.notifier).state = t;
        }
      },
    );

    return PopScope(
      // Back goes back within the tab, then to Home, then leaves the app
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (tabNavigator.currentState?.canPop() ?? false) {
          tabNavigator.currentState!.pop();
        } else if (tab != ShellTab.home) {
          ref.read(shellTabProvider.notifier).state = ShellTab.home;
        } else {
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        extendBody: true,
        body: appearance.playerPosition == DockPosition.top
            ? Column(
                children: [
                  SafeArea(bottom: false, child: controls),
                  Expanded(child: pages),
                ],
              )
            : pages,
        bottomNavigationBar: appearance.playerPosition == DockPosition.bottom
            ? controls
            : null,
      ),
    );
  }
}

class _ShellControls extends ConsumerWidget {
  final ShellTab current;
  final ValueChanged<ShellTab> onSelect;

  const _ShellControls({required this.current, required this.onSelect});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(appearanceSettingsProvider);
    final nav = _NavBar(current: current, onSelect: onSelect);
    const player = Column(
      mainAxisSize: MainAxisSize.min,
      children: [ListenAlongBanner(), ContinueBanner(), MiniPlayer()],
    );
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: appearance.navigationPosition == NavigationPosition.leading
          ? [nav, player]
          : [player, nav],
    );
    return AppearanceSurface(
      radiusScale: 0,
      color: AppConstants.background,
      child: content,
    );
  }
}

class _NavBar extends StatelessWidget {
  final ShellTab current;
  final ValueChanged<ShellTab> onSelect;

  const _NavBar({required this.current, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    Widget item(ShellTab tab, IconData icon, String label) {
      final selected = tab == current;
      final color = selected
          ? AppConstants.textPrimary
          : AppConstants.textTertiary;
      return Expanded(
        child: Semantics(
          selected: selected,
          button: true,
          label: label,
          excludeSemantics: true,
          child: InkResponse(
            onTap: () => onSelect(tab),
            radius: 36,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // A pill behind the current tab's icon
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    width: selected ? 60 : 36,
                    height: 30,
                    decoration: BoxDecoration(
                      color: selected
                          ? Colors.white.withOpacity(0.12)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(15),
                    ),
                    child: Icon(icon, size: 22, color: color),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: AppFont.small,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: color,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      color: Colors.transparent,
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
      child: Row(
        children: [
          item(ShellTab.home, LucideIcons.house, 'Home'),
          item(ShellTab.search, LucideIcons.search, 'Search'),
          item(ShellTab.library, LucideIcons.library, 'Library'),
        ],
      ),
    );
  }
}
