import 'package:ascent_core/application/artist_controller.dart';
import 'package:ascent_core/application/artist_credits.dart';
import 'package:ascent_core/data/datasources/deezer_credits_service.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:ascent_music/presentation/windows_shell/widgets/artist_profile_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeCredits extends DeezerCreditsService {
  @override
  Future<Map<String, List<SongArtist>>> artistsFor(List<String> ids) async => {
    '398055742': [
      (id: 9822974, name: 'XXXTentacion'),
      (id: 11934257, name: 'Trippie Redd'),
    ],
  };
}

void main() {
  testWidgets('a song shows all its artists, each opening their page', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    const track = MusicTrack(
      id: 'deezer_398055742',
      title: 'Fuck Love',
      artist: 'XXXTentacion',
      album: '17',
      streamUrl: '',
      duration: Duration(seconds: 146),
      source: TrackSource.deezerPreview,
      extraMetadata: {'deezerArtistId': 9822974},
    );
    final container = ProviderContainer(
      overrides: [
        artistCreditsProvider.overrideWith(
          (ref) => ArtistCreditsController(service: _FakeCredits()),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: ArtistLink(track: track)),
        ),
      ),
    );
    // The main artist right away, the rest once looked up
    expect(find.text('XXXTentacion', findRichText: true), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(
      find.text('XXXTentacion, Trippie Redd', findRichText: true),
      findsOneWidget,
    );

    // Clicking the second name opens Trippie Redd's page
    final text = tester.renderObject<RenderParagraph>(
      find.text('XXXTentacion, Trippie Redd', findRichText: true),
    );
    final box = text.getBoxesForSelection(
      const TextSelection(baseOffset: 15, extentOffset: 20),
    );
    final origin = tester.getTopLeft(
      find.text('XXXTentacion, Trippie Redd', findRichText: true),
    );
    await tester.tapAt(origin + box.first.toRect().center);
    expect(container.read(openArtistProvider)?.name, 'Trippie Redd');
    expect(container.read(openArtistProvider)?.deezerId, 11934257);
    // Lets the lookups be saved
    await tester.pump(const Duration(seconds: 3));
  });
}
