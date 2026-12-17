import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/datasources/artist_profile_service.dart';
import '../domain/models/artist_profile.dart';
import '../domain/models/music_track.dart';
import 'library_controller.dart';

final artistProfileServiceProvider = Provider((ref) => ArtistProfileService());

/// The artist whose page is showing (with [ActiveView.artist]).
final openArtistProvider = StateProvider<ArtistRef?>((ref) => null);

/// Deezer's profile for an artist (photo, top songs, albums, similar).
final artistProfileProvider = FutureProvider.family<ArtistProfile?, ArtistRef>((
  ref,
  artist,
) async {
  final service = ref.read(artistProfileServiceProvider);
  final id =
      artist.deezerId ?? (await service.findArtist(artist.name))?.deezerId;
  if (id == null) return null;
  return service.loadProfile(id);
});

/// Listeners, origin, genres and bio (slower, from other sources).
final artistDetailsProvider =
    FutureProvider.family<ArtistDetails, ({int deezerId, String name})>(
      (ref, artist) => ref
          .read(artistProfileServiceProvider)
          .loadDetails(artist.deezerId, artist.name),
    );

/// The artist a search is for, if the query is an artist's name.
final artistSearchMatchProvider = FutureProvider.family<ArtistSummary?, String>(
  (ref, query) =>
      ref.read(artistProfileServiceProvider).artistMatchingQuery(query),
);

/// Shows [artist]'s page.
void openArtist(WidgetRef ref, ArtistRef artist) {
  ref.read(openArtistProvider.notifier).state = artist;
  ref.read(libraryControllerProvider.notifier).navigateTo(ActiveView.artist);
}

/// The page of [track]'s (main) artist.
void openArtistOf(WidgetRef ref, MusicTrack track) =>
    openArtist(ref, artistRefOf(track));

ArtistRef artistRefOf(MusicTrack track) {
  final id = track.extraMetadata?['deezerArtistId'];
  // "A, B" / "A feat. B": the first one is the song's artist ("A & B" is
  // often a duo's name, so it's kept)
  final name = track.artist
      .split(RegExp(r',| feat\.? | ft\.? ', caseSensitive: false))
      .first
      .trim();
  return (
    deezerId: id is num ? id.toInt() : int.tryParse('${id ?? ''}'),
    name: name.isEmpty ? track.artist : name,
  );
}
