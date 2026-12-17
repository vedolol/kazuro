import 'package:ascent_core/application/discovery_controller.dart';
import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_music/application/navigation_controller.dart';
import 'package:ascent_core/application/artist_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('back and forward walk through the pages visited', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final nav = container.read(navigationProvider.notifier);
    final library = container.read(libraryControllerProvider.notifier);
    ActiveView view() => container.read(libraryControllerProvider).activeView;

    expect(container.read(navigationProvider).canGoBack, isFalse);
    library.navigateTo(ActiveView.liked);
    container.read(currentLocationProvider);
    container.read(openArtistProvider.notifier).state = (
      deezerId: 27,
      name: 'Daft Punk',
    );
    library.navigateTo(ActiveView.artist);
    container.read(currentLocationProvider);
    container.read(openAlbumProvider.notifier).state = 302127;
    library.navigateTo(ActiveView.album);
    container.read(currentLocationProvider);

    expect(container.read(navigationProvider).back.length, 3);
    nav.goBack();
    expect(view(), ActiveView.artist);
    expect(container.read(openArtistProvider)?.name, 'Daft Punk');
    nav.goBack();
    expect(view(), ActiveView.liked);
    nav.goForward();
    expect(view(), ActiveView.artist);
    expect(container.read(navigationProvider).canGoForward, isTrue);

    // Going somewhere new drops the forward history
    library.navigateTo(ActiveView.downloads);
    container.read(currentLocationProvider);
    expect(container.read(navigationProvider).canGoForward, isFalse);
    nav.goBack();
    expect(view(), ActiveView.artist);
  });
}
