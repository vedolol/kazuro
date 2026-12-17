import 'package:ascent_core/data/datasources/playlist_import_service.dart';
import 'package:ascent_core/data/datasources/yt_dlp_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('understands Spotify and YouTube playlist links', () {
    final sp = parsePlaylistLink(
      'https://open.spotify.com/playlist/37i9dQZF1DXcBWIGoYBM5M?si=abc123',
    );
    expect(sp?.kind, PlaylistSourceKind.spotify);
    expect(sp?.ref, 'playlist/37i9dQZF1DXcBWIGoYBM5M');
    expect(
      parsePlaylistLink(
        'https://open.spotify.com/intl-de/album/4aawyAB9vmqN3uQ7FjRGTy',
      )?.ref,
      'album/4aawyAB9vmqN3uQ7FjRGTy',
    );
    expect(
      parsePlaylistLink('spotify:playlist:37i9dQZF1DXcBWIGoYBM5M')?.ref,
      'playlist/37i9dQZF1DXcBWIGoYBM5M',
    );

    final yt = parsePlaylistLink(
      'https://www.youtube.com/watch?v=abc&list=PLx0sYbCqOb8TBPRdmBHs5Iftvv9TPboYG',
    );
    expect(yt?.kind, PlaylistSourceKind.youtube);
    expect(
      yt?.ref,
      'https://www.youtube.com/playlist?list=PLx0sYbCqOb8TBPRdmBHs5Iftvv9TPboYG',
    );
    expect(
      parsePlaylistLink(
        'https://music.youtube.com/playlist?list=RDCLAK5uy_kmPRjHDECIcuVwnKsx2Ng7fyNgFKWNJFs',
      )?.ref,
      startsWith('https://music.youtube.com/'),
    );

    expect(
      parsePlaylistLink(
        'https://open.spotify.com/track/4rzfv0JLZfVhOhbSQ8o5jZ',
      ),
      isNull,
    );
    expect(parsePlaylistLink('hello'), isNull);
  });

  test('splits music video titles into artist and title', () {
    expect(
      splitVideoTitle(
        'Olivia Rodrigo - drop dead (Official Music Video)',
        'Olivia Rodrigo',
      ),
      (artist: 'Olivia Rodrigo', title: 'drop dead'),
    );
    expect(splitVideoTitle('Dracula', 'Tame Impala - Topic'), (
      artist: 'Tame Impala',
      title: 'Dracula',
    ));
    expect(
      splitVideoTitle('Blinding Lights [Official Audio]', 'TheWeekndVEVO'),
      (artist: 'TheWeeknd', title: 'Blinding Lights'),
    );
  });

  test('reads yt-dlp playlist output', () {
    final r = YtDlpService.parsePlaylistOutput(
      'My Mix\t78wrful9cVU\tdrop dead\tOlivia Rodrigo\t251.0\nMy Mix\tNA\tbroken\tNA\tNA\nMy Mix\t6KjVYeQ9SRw\tDracula\tNA\tNA\n',
    );
    expect(r.name, 'My Mix');
    expect(r.entries.map((e) => e.id), ['78wrful9cVU', '6KjVYeQ9SRw']);
    expect(r.entries.first.duration, const Duration(seconds: 251));
    expect(r.entries.last.uploader, '');
  });
}
