import 'package:ascent_core/application/artist_controller.dart';
import 'package:ascent_core/data/datasources/artist_profile_service.dart';
import 'package:ascent_core/domain/models/artist_profile.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:ascent_core/presentation/music_map.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('music map opens related artists and collaborators', (
    tester,
  ) async {
    const profile = ArtistProfile(
      deezerId: 1,
      name: 'Root Artist',
      topTracks: [
        MusicTrack(
          id: 'song',
          title: 'Song',
          artist: 'Root Artist feat. Guest Artist',
          album: 'Album',
          streamUrl: '',
          duration: Duration(minutes: 3),
          source: TrackSource.streamFull,
        ),
      ],
      related: [ArtistSummary(deezerId: 2, name: 'Related Artist')],
    );
    ArtistRef? opened;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          artistProfileServiceProvider.overrideWithValue(
            _FakeArtistProfileService(),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 800,
              child: MusicMap(
                profile: profile,
                onArtistTap: (artist) => opened = artist,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Music map'), findsOneWidget);
    expect(find.text('Root Artist'), findsOneWidget);
    expect(find.text('Guest Artist'), findsAtLeastNWidgets(1));
    expect(find.text('Related Artist'), findsOneWidget);
    expect(find.text('Second Ring Artist'), findsOneWidget);

    await tester.tap(find.text('Related Artist').first);
    await tester.pumpAndSettle();
    expect(find.text('Similar artist'), findsOneWidget);
    expect(find.textContaining('direct catalog neighbor'), findsOneWidget);
    expect(opened, isNull);
    await tester.tap(find.text('Open artist'));
    expect(opened, (deezerId: 2, name: 'Related Artist'));

    await tester.tap(find.text('Guest Artist').first);
    await tester.pumpAndSettle();
    expect(find.text('Direct collaborator'), findsOneWidget);
    expect(find.textContaining('“Song”'), findsOneWidget);
    await tester.tap(find.text('Open artist'));
    expect(opened, (deezerId: null, name: 'Guest Artist'));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          artistProfileServiceProvider.overrideWithValue(
            _FakeArtistProfileService(),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(
                width: 390,
                child: MusicMap(profile: profile, onArtistTap: (_) {}),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Second Ring Artist'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

class _FakeArtistProfileService extends ArtistProfileService {
  @override
  Future<List<ArtistSummary>> loadRelatedArtists(
    int deezerId, {
    int limit = 12,
  }) async => deezerId == 2
      ? const [ArtistSummary(deezerId: 3, name: 'Second Ring Artist')]
      : const [];

  @override
  Future<ArtistDetails> loadDetails(int deezerId, String name) async =>
      ArtistDetails(
        area: deezerId == 1 || deezerId == 2 ? 'Same Place' : null,
        genres: deezerId == 1 || deezerId == 2 ? const ['pop'] : const [],
      );
}
