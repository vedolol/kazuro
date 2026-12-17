import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/models/music_track.dart';
import 'library_controller.dart';
import 'recommendations.dart';

@immutable
class TasteAnchor {
  final String name;
  final MusicTrack sample;

  const TasteAnchor({required this.name, required this.sample});
}

final tasteLabSelectionProvider = StateProvider<Set<String>>((ref) => {});
final tasteLabAdventureProvider = StateProvider<double>((ref) => 0.35);
final tasteLabRoundProvider = StateProvider<int>((ref) => 0);

final tasteLabTracksProvider = Provider<List<MusicTrack>>((ref) {
  final library = ref.watch(libraryControllerProvider);
  return tasteLabTracks(library);
});

final tasteLabAnchorsProvider = Provider<List<TasteAnchor>>((ref) {
  final tracks = ref.watch(tasteLabTracksProvider);
  return [
    for (final seed in RecommendationService.seedArtists(tracks, count: 10))
      TasteAnchor(name: seed.name, sample: seed.sample),
  ];
});

Set<String> effectiveTasteSelection(
  List<TasteAnchor> anchors,
  Set<String> selected,
) => selected.isEmpty
    ? {for (final anchor in anchors.take(3)) anchor.name}
    : selected;

final tasteLabRecommendationsProvider =
    FutureProvider.autoDispose<List<MusicTrack>>((ref) async {
      final allTracks = ref.watch(tasteLabTracksProvider);
      final anchors = ref.watch(tasteLabAnchorsProvider);
      final selected = effectiveTasteSelection(
        anchors,
        ref.watch(tasteLabSelectionProvider),
      );
      final adventure = ref.watch(tasteLabAdventureProvider);
      final round = ref.watch(tasteLabRoundProvider);
      final seeds = allTracks
          .where(
            (track) => selected.contains(
              RecommendationService.firstArtist(track.artist),
            ),
          )
          .toList();
      final found = await ref
          .read(recommendationServiceProvider)
          .forTracks(
            seeds.isEmpty ? allTracks : seeds,
            limit: 24,
            round: round + (adventure * 5).round(),
          );
      return ref.read(libraryControllerProvider).withoutHidden(found);
    });

@visibleForTesting
List<MusicTrack> tasteLabTracks(LibraryState library) {
  final seen = <String>{};
  return [
    for (final track in [
      ...library.likedTracks,
      ...library.recentlyPlayed,
      for (final playlist in library.playlists) ...playlist.tracks,
    ])
      if (seen.add(track.id)) track,
  ];
}
