import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ascent_core/application/offline_manager.dart';
import 'package:ascent_core/data/datasources/youtube_player_api_service.dart';

// Hits YouTube. Run: flutter test -j 1 test/zz_live_stream_test.dart
// ignore_for_file: avoid_print
void main() {
  test('the player API links songs quickly and they download fast', () async {
    final api = YoutubePlayerApiService();
    final folder = await Directory.systemTemp.createTemp('ascent_live');
    try {
      for (final id in ['HzYrZoALCCA', 'fJ9rUzIMcZQ', 'JGwWNGJdvx8']) {
        final lookup = Stopwatch()..start();
        final url = await api.audioUrl(id);
        print('$id: link in ${lookup.elapsedMilliseconds} ms');
        expect(url, startsWith('https://'));
        final size = int.parse(Uri.parse(url!).queryParameters['clen']!);

        final file = File('${folder.path}/$id.part');
        final download = Stopwatch()..start();
        await OfflineManager.downloadInRanges(Dio(), url, file);
        print(
          '$id: ${(size / 1e6).toStringAsFixed(1)} MB in '
          '${download.elapsedMilliseconds} ms',
        );
        expect(await file.length(), size);
        // Without ranges YouTube trickled a song for over a minute
        expect(download.elapsed, lessThan(const Duration(seconds: 20)));
      }
    } finally {
      await folder.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
