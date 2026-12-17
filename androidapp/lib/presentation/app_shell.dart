import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/presentation/continue_banner.dart';
import 'package:ascent_core/presentation/listen_along_ui.dart';
import 'package:ascent_core/presentation/kazuro_ui.dart';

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
        backgroundColor: Colors.transparent,
        body: pages,
        bottomNavigationBar: controls,
      ),
    );
  }
}

class _ShellControls extends StatelessWidget {
  final ShellTab current;
  final ValueChanged<ShellTab> onSelect;

  const _ShellControls({required this.current, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    // Pages scroll under a fade into the background, with the mini player
    // and the pill navigation floating on top
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            AppConstants.background.withOpacity(0),
            AppConstants.background.withOpacity(0.92),
            AppConstants.background,
          ],
          stops: const [0, 0.14, 1],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 18),
          const ListenAlongBanner(),
          const ContinueBanner(),
          const MiniPlayer(),
          _NavBar(current: current, onSelect: onSelect),
        ],
      ),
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
          ? AppConstants.background
          : AppConstants.textSecondary;
      return Expanded(
        flex: selected ? 5 : 3,
        child: Semantics(
          selected: selected,
          button: true,
          label: label,
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onSelect(tab),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              height: 48,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              decoration: BoxDecoration(
                color: selected ? AppConstants.textPrimary : Colors.transparent,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 21, color: color),
                  if (selected) ...[
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        style: TextStyle(
                          fontSize: AppFont.body,
                          fontWeight: FontWeight.w700,
                          color: color,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        8,
        20,
        MediaQuery.paddingOf(context).bottom + 10,
      ),
      child: Container(
        padding: const EdgeInsets.all(5),
        decoration: floatingDecoration(radius: 999),
        child: Row(
          children: [
            item(ShellTab.home, LucideIcons.house, 'Home'),
            item(ShellTab.search, LucideIcons.compass, 'Explore'),
            item(ShellTab.library, LucideIcons.libraryBig, 'Library'),
          ],
        ),
      ),
    );
  }
}
