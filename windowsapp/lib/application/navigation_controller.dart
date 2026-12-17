import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ascent_core/domain/models/artist_profile.dart';
import 'package:ascent_core/application/artist_controller.dart';
import 'package:ascent_core/application/discovery_controller.dart';
import 'package:ascent_core/application/library_controller.dart';

/// A page of the app: which view, and which playlist / artist / album or
/// search it shows.
@immutable
class NavLocation {
  final ActiveView view;
  final String? playlistId;
  final ArtistRef? artist;
  final int? albumId;

  /// The search text when this page was left (not part of "same page":
  /// typing doesn't create history).
  final String query;

  const NavLocation({
    required this.view,
    this.playlistId,
    this.artist,
    this.albumId,
    this.query = '',
  });

  bool samePage(NavLocation other) =>
      view == other.view &&
      playlistId == other.playlistId &&
      artist == other.artist &&
      albumId == other.albumId;
}

/// The page showing now, from the library's view and the open artist/album.
final currentLocationProvider = Provider<NavLocation>((ref) {
  final view = ref.watch(libraryControllerProvider.select((s) => s.activeView));
  return NavLocation(
    view: view,
    playlistId: ref.watch(
      libraryControllerProvider.select((s) => s.selectedPlaylistId),
    ),
    artist: view == ActiveView.artist ? ref.watch(openArtistProvider) : null,
    albumId: view == ActiveView.album ? ref.watch(openAlbumProvider) : null,
    query: ref.watch(libraryControllerProvider.select((s) => s.searchQuery)),
  );
});

@immutable
class NavHistory {
  final List<NavLocation> back;
  final List<NavLocation> forward;

  const NavHistory({this.back = const [], this.forward = const []});

  bool get canGoBack => back.isNotEmpty;
  bool get canGoForward => forward.isNotEmpty;
}

/// Back / forward between pages, like a browser. Every page change is
/// recorded automatically (sidebar, artist and album links, search...).
class NavigationController extends StateNotifier<NavHistory> {
  final Ref _ref;
  bool _restoring = false;
  NavLocation? _current;

  static const _maxDepth = 60;

  NavigationController(this._ref) : super(const NavHistory()) {
    _current = _ref.read(currentLocationProvider);
    _ref.listen<NavLocation>(currentLocationProvider, (previous, next) {
      final left = _current;
      _current = next;
      if (_restoring || left == null || left.samePage(next)) return;
      final back = [...state.back, left];
      state = NavHistory(
        back: back.length > _maxDepth
            ? back.sublist(back.length - _maxDepth)
            : back,
      );
    });
  }

  void goBack() {
    if (!state.canGoBack || _current == null) return;
    final target = state.back.last;
    state = NavHistory(
      back: state.back.sublist(0, state.back.length - 1),
      forward: [...state.forward, _current!],
    );
    _show(target);
  }

  void goForward() {
    if (!state.canGoForward || _current == null) return;
    final target = state.forward.last;
    state = NavHistory(
      back: [...state.back, _current!],
      forward: state.forward.sublist(0, state.forward.length - 1),
    );
    _show(target);
  }

  void _show(NavLocation target) {
    _restoring = true;
    try {
      if (target.artist != null) {
        _ref.read(openArtistProvider.notifier).state = target.artist;
      }
      if (target.albumId != null) {
        _ref.read(openAlbumProvider.notifier).state = target.albumId;
      }
      final library = _ref.read(libraryControllerProvider.notifier);
      if (target.view == ActiveView.search &&
          target.query != _ref.read(libraryControllerProvider).searchQuery) {
        library.performSearch(target.query);
      }
      library.navigateTo(target.view, playlistId: target.playlistId);
      _current = _ref.read(currentLocationProvider);
    } finally {
      _restoring = false;
    }
  }
}

final navigationProvider =
    StateNotifierProvider<NavigationController, NavHistory>(
      (ref) => NavigationController(ref),
    );
