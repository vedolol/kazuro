import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:flutter_test/flutter_test.dart';

MusicTrack _t(String title, String artist, {int rank = 0, int explicitContent = 1, TrackSource source = TrackSource.deezerPreview}) => MusicTrack(
      id: '$title|$artist|${source.name}|$rank',
      title: title,
      artist: artist,
      album: '',
      streamUrl: 'http://x',
      duration: const Duration(minutes: 3),
      source: source,
      extraMetadata: {'deezerRank': rank, 'explicitContent': explicitContent},
    );

void main() {
  test('drops fuzzy matches and puts the most popular match first', () {
    final results = rankSearchResults('the largest', [
      _t('The Hardest Part', 'Olivia Dean', rank: 783790),
      _t('The Largest', 'Lil Scoom89', rank: 239347),
      _t('The Harvest', 'Tribal Seeds', rank: 341734),
      _t('The Largest X Donde Estas Yolanda', 'Ghelt', rank: 300795),
      _t('The Latest', 'DC', rank: 242245),
      _t('The Largest', 'BigXthaPlug', rank: 656411),
      _t('The Lazy Song', 'Bruno Mars', rank: 900000),
    ]);
    expect(results.map((t) => '${t.title} - ${t.artist}'), [
      'The Largest - BigXthaPlug',
      'The Largest X Donde Estas Yolanda - Ghelt',
      'The Largest - Lil Scoom89',
    ]);
  });

  test('matches across artist and title, dedupes, keeps local files first', () {
    final results = rankSearchResults('daft punk get lucky', [
      _t('Instant Crush', 'Daft Punk', rank: 700000),
      _t('Get Lucky', 'Daft Punk', rank: 800000),
      _t('Get Lucky', 'Daft Punk', rank: 100),
      _t('Get Lucky', 'Daft Punk', source: TrackSource.localFile),
    ]);
    expect(results.first.source, TrackSource.localFile);
    expect(results, hasLength(1));
  });

  test('last word may be partially typed, earlier words may not', () {
    final results = rankSearchResults('blinding li', [
      _t('Blinding Lights', 'The Weeknd', rank: 5),
      _t('Blind Lies', 'Someone', rank: 9),
    ]);
    expect(results.map((t) => t.title), ['Blinding Lights']);
  });

  test('keeps the uncensored release when a censored one is more popular', () {
    final results = rankSearchResults('the largest', [
      _t('The Largest', 'BigXthaPlug', rank: 900000, explicitContent: 3),
      _t('The Largest', 'BigXthaPlug', rank: 650000, explicitContent: 1),
    ]);
    expect(results.single.extraMetadata?['explicitContent'], 1);
  });
}
