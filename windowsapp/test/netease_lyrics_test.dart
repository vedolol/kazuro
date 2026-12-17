import 'package:ascent_core/data/datasources/kugou_lyrics_service.dart';
import 'package:ascent_core/data/datasources/netease_lyrics_service.dart';
import 'package:ascent_core/domain/models/lyric_models.dart';
import 'package:flutter_test/flutter_test.dart';

LyricsDocument _lines(Map<int, String> byMs) => LyricsDocument(
  lines: [
    for (final e in byMs.entries)
      LyricLine(
        startTime: Duration(milliseconds: e.key),
        endTime: Duration.zero,
        rawText: e.value,
        words: const [],
      ),
  ],
);

void main() {
  const yrc = '''
[0,1000](0,1000,0)作词 : Someone
[23550,120](23550,120,0)Yeah
[27360,1290](27360,240,0)I've (27600,90,0)been (27690,360,0)tryna (28050,600,0)call
[30150,2610](30150,240,0)I've (30390,210,0)been (30600,120,0)on (30720,240,0)my (30960,210,0)own
[33000,1000](33000,500,0)Maybe (33500,500,0)you
''';

  test('parses word timings and drops credit lines', () {
    final doc = NeteaseLyricsService.parseYrc(yrc);
    expect(doc.isEnhancedWordSynced, isTrue);
    expect(doc.lines.map((l) => l.rawText), [
      'Yeah',
      "I've been tryna call",
      "I've been on my own",
      'Maybe you',
    ]);
    expect(doc.lines[1].words[2].text, 'tryna');
    expect(
      doc.lines[1].words[2].startTime,
      const Duration(milliseconds: 27690),
    );
  });

  test('shifts word timings onto the reference recording', () {
    final words = NeteaseLyricsService.parseYrc(yrc);
    final aligned = alignWordLyrics(
      words,
      _lines({
        17360: "I've been tryna call",
        20150: "I've been on my own",
        23000: 'Maybe you',
      }),
    )!;
    expect(aligned.lines[1].startTime, const Duration(milliseconds: 17360));
    expect(
      aligned.lines[1].words[2].startTime,
      const Duration(milliseconds: 17690),
    );
  });

  test('rejects word lyrics whose text does not match (a different song)', () {
    final words = NeteaseLyricsService.parseYrc(yrc);
    expect(
      alignWordLyrics(
        words,
        _lines({
          1000: 'Completely',
          2000: 'different',
          3000: 'song',
          4000: 'here',
        }),
      ),
      isNull,
    );
  });

  test('parses Kugou KRC with word offsets relative to the line', () {
    final doc = KugouLyricsService.parseKrc(
      '[ar:Someone]\n[2075,1500]<0,300,0>Nobody <300,400,0>pray <700,300,0>for <1000,500,0>me',
    );
    expect(doc.lines.single.rawText, 'Nobody pray for me');
    expect(
      doc.lines.single.words[1].startTime,
      const Duration(milliseconds: 2375),
    );
  });

  test('sanitizing drops title/credit lines and decodes entities', () {
    final doc = KugouLyricsService.parseKrc(
      [
        '[279,100]<0,100,0>HUMBLE. <0,0,0>(谦卑.) <0,0,0>- <0,0,0>Kendrick <0,0,0>Lamar',
        '[411,100]<0,100,0>Written <0,0,0>by <0,0,0>： <0,0,0>Kendrick',
        '[901,100]<0,100,0>HUMBLE. <0,0,0>- <0,0,0>Kendrick <0,0,0>Lamar',
        '[2075,1500]<0,300,0>Nobody <300,400,0>pray',
        '[3671,1500]<0,300,0>It&apos;s <300,400,0>been',
      ].join('\n'),
    );
    final clean = sanitizeWordLyrics(
      doc,
      title: 'HUMBLE.',
      artist: 'Kendrick Lamar',
    );
    expect(clean.lines.map((l) => l.rawText), ['Nobody pray', "It's been"]);
    expect(clean.lines[1].words.first.text, "It's");
  });

  test('alignment tolerates small transcription differences', () {
    final words = NeteaseLyricsService.parseYrc(yrc);
    final aligned = alignWordLyrics(
      words,
      _lines({
        17360: "I been tryna call",
        20150: "I've been on my own yeah",
        23000: 'Maybe you',
      }),
    );
    expect(aligned, isNotNull);
    expect(aligned!.lines[1].startTime, const Duration(milliseconds: 17360));
  });

  test('fills in starred-out words from the reference lyrics', () {
    final words = KugouLyricsService.parseKrc(
      [
        '[1000,1500]<0,300,0>Got <300,400,0>this <700,300,0>rap <1000,500,0>**** <1200,300,0>here',
        '[3000,1500]<0,300,0>Did <300,400,0>a <700,300,0>show <1000,500,0>out <1200,300,0>tonight',
        '[5000,1500]<0,300,0>Moved <300,400,0>out <700,300,0>the <1000,500,0>trenches <1200,300,0>now',
      ].join('\n'),
    );
    final aligned = alignWordLyrics(
      words,
      _lines({
        1000: 'Got this rap shit here',
        3000: 'Did a show out tonight',
        5000: 'Moved out the trenches now',
      }),
    )!;
    expect(aligned.lines.first.rawText, 'Got this rap shit here');
    expect(aligned.lines.first.words[3].text, 'shit');
  });
}
