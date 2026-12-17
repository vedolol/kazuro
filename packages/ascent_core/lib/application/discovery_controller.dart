import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/datasources/discovery_service.dart';
import '../domain/models/artist_profile.dart';
import '../domain/models/music_track.dart';
import 'library_controller.dart';
import 'listening_stats.dart';
import 'sync_controller.dart';

final discoveryServiceProvider = Provider((ref) => DiscoveryService());

/// Artists the user follows (shown under Library > Following, and used for
/// new releases).
class FollowController extends StateNotifier<List<ArtistSummary>> {
  static const _pref = 'ascent_followed_artists_v1';
  SharedPreferences? _prefs;

  final Ref _ref;

  FollowController(this._ref) : super(const []) {
    _load();
  }

  Future<void> _load() async {
    final prefs = _prefs = await SharedPreferences.getInstance();
    try {
      final list = jsonDecode(prefs.getString(_pref) ?? '[]') as List;
      state = [
        for (final item in list)
          if (item is Map)
            artistSummaryFromJson(Map<String, dynamic>.from(item)),
      ];
    } catch (_) {}
    _ref
        .read(syncControllerProvider.notifier)
        .syncValue(
          'follows',
          read: () => [for (final a in state) a.toJson()],
          apply: (value) {
            if (value is! List) return;
            state = [
              for (final item in value)
                if (item is Map)
                  artistSummaryFromJson(Map<String, dynamic>.from(item)),
            ];
            _save();
          },
        );
  }

  Future<void> _save() async {
    await _prefs?.setString(
      _pref,
      jsonEncode([for (final a in state) a.toJson()]),
    );
  }

  bool isFollowing(int deezerId) => state.any((a) => a.deezerId == deezerId);

  Future<void> toggle(ArtistSummary artist) async {
    state = isFollowing(artist.deezerId)
        ? [
            for (final a in state)
              if (a.deezerId != artist.deezerId) a,
          ]
        : [artist, ...state];
    _ref.read(syncControllerProvider.notifier).valueChanged();
    await _save();
  }
}

final followProvider =
    StateNotifierProvider<FollowController, List<ArtistSummary>>(
      (ref) => FollowController(ref),
    );

/// The album whose page is showing (with [ActiveView.album]).
final openAlbumProvider = StateProvider<int?>((ref) => null);

final albumProvider = FutureProvider.family<AlbumDetails?, int>(
  (ref, id) => ref.read(discoveryServiceProvider).loadAlbum(id),
);

/// Shows the album page for Deezer album [albumId].
void openAlbum(WidgetRef ref, int albumId) {
  ref.read(openAlbumProvider.notifier).state = albumId;
  ref.read(libraryControllerProvider.notifier).navigateTo(ActiveView.album);
}

/// The Deezer album a song is on, when known.
int? albumIdOf(MusicTrack track) {
  final id = track.extraMetadata?['deezerAlbumId'];
  return id is num ? id.toInt() : int.tryParse('${id ?? ''}');
}

/// Recent releases from followed artists and the artists played most.
final newReleasesProvider = FutureProvider<List<NewRelease>>((ref) async {
  final followed = ref.watch(followProvider);
  final topNames = ref
      .read(listeningStatsProvider)
      .topArtists
      .take(8)
      .map((a) => a.name)
      .toList();
  final service = ref.read(discoveryServiceProvider);

  final artists = <({int id, String name})>[
    for (final a in followed.take(20)) (id: a.deezerId, name: a.name),
  ];
  final known = {for (final a in artists) a.name.toLowerCase()};
  final looked = await Future.wait([
    for (final name in topNames)
      if (!known.contains(name.toLowerCase()))
        service.artistIdFor(name).then((id) => (id: id, name: name)),
  ]);
  for (final a in looked) {
    if (a.id != null) artists.add((id: a.id!, name: a.name));
  }
  if (artists.isEmpty) return const [];
  return (await service.newReleases(artists)).take(20).toList();
});


final creditsProvider = FutureProvider.family<SongCredits, MusicTrack>(
  (ref, track) => ref.read(discoveryServiceProvider).credits(track),
);
