import 'package:ascent_core/data/datasources/lyrics_com_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads titles, artists and lyric excerpts from a search page', () {
    const html = '''
      <div class="sec-lyric">
        <pre class="lyric-body" onclick="location.href='https://www.lyrics.com/lyric-lf/101/Clarion/Hello+Juliet';">First line
And then <em>proceed</em> 'til I lose it all</pre>
      </div>
      <div class="sec-lyric">
        <pre class="lyric-body" onclick="location.href='https://www.lyrics.com/lyric/202/Blondie/Call+Me';">Call me &amp; I will answer</pre>
      </div>
      <div class="sec-lyric">
        <pre class="lyric-body" onclick="location.href='https://www.lyrics.com/lyric-lf/101/Clarion/Hello+Juliet';">Duplicate result</pre>
      </div>
    ''';

    final results = parseLyricsComResults(html, 'proceed');
    expect(results, hasLength(2));
    expect(results.first.title, 'Hello Juliet');
    expect(results.first.artist, 'Clarion');
    expect(results.first.excerpt, "And then proceed 'til I lose it all");
    expect(results.first.id, '101');
    expect(results.last.title, 'Call Me');
    expect(results.last.artist, 'Blondie');
    expect(results.last.excerpt, 'Call me & I will answer');
  });
}
