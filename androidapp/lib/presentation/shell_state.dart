import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Bottom navigation tabs.
enum ShellTab { home, search, library }

final shellTabProvider = StateProvider<ShellTab>((ref) => ShellTab.home);

/// The app's top-level navigator (the now-playing screen opens on it, above
/// the bottom navigation).
final rootNavigatorKey = GlobalKey<NavigatorState>();

/// One navigator per tab, so pages opened in a tab keep the bottom
/// navigation and each tab remembers where it was.
final tabNavigatorKeys = {
  for (final tab in ShellTab.values) tab: GlobalKey<NavigatorState>(),
};

/// Switches to [tab] and returns it to its first page, closing anything
/// opened on top (e.g. the now-playing screen).
void goToTabRoot(WidgetRef ref, ShellTab tab) {
  rootNavigatorKey.currentState?.popUntil((route) => route.isFirst);
  tabNavigatorKeys[tab]?.currentState?.popUntil((route) => route.isFirst);
  ref.read(shellTabProvider.notifier).state = tab;
}

/// Bottom padding for a scrolling page, so its end clears the mini player
/// and navigation bar drawn over it.
double bottomInset(BuildContext context) =>
    MediaQuery.paddingOf(context).bottom + 40;
