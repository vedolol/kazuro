import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ascent_core/application/offline_manager.dart';
import 'package:ascent_core/data/datasources/youtube_player_api_service.dart';
import 'package:ascent_core/domain/models/music_track.dart';

/// A local server for one file that answers range requests, and can drop
/// connections halfway, ignore ranges or refuse the link.
class _FileServer {
  final Uint8List bytes;
  final bool ignoreRanges;
  final int status;

  /// How many responses to cut off halfway through.
  int dropsLeft;
  final List<String?> ranges = [];
  late final HttpServer _server;

  _FileServer(
    int size, {
    this.dropsLeft = 0,
    this.ignoreRanges = false,
    this.status = 200,
  }) : bytes = Uint8List.fromList(List.generate(size, (i) => i * 7 % 251));

  String get url => 'http://127.0.0.1:${_server.port}/videoplayback';

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((request) async {
      final range = request.headers.value(HttpHeaders.rangeHeader);
      ranges.add(range);
      final response = request.response;
      if (status != 200) {
        response.statusCode = status;
        await response.close();
        return;
      }
      var start = 0;
      var end = bytes.length - 1;
      final match = RegExp(r'bytes=(\d+)-(\d*)').firstMatch(range ?? '');
      if (match != null && !ignoreRanges) {
        start = int.parse(match.group(1)!);
        if (match.group(2)!.isNotEmpty) {
          end = int.parse(match.group(2)!).clamp(0, bytes.length - 1);
        }
        response.statusCode = HttpStatus.partialContent;
        response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-$end/${bytes.length}',
        );
      }
      final body = bytes.sublist(start, end + 1);
      response.contentLength = body.length;
      if (dropsLeft > 0) {
        dropsLeft--;
        final socket = await response.detachSocket();
        socket.add(body.sublist(0, body.length ~/ 2));
        await socket.flush();
        socket.destroy();
        return;
      }
      response.add(body);
      await response.close();
    });
  }

  Future<void> stop() => _server.close(force: true);
}

void main() {
  late Directory folder;
  setUp(() async {
    folder = await Directory.systemTemp.createTemp('ascent_offline_test');
  });
  tearDown(() => folder.delete(recursive: true));

  Future<Uint8List> download(
    _FileServer server, {
    String query = '',
    List<double>? progress,
  }) async {
    final file = File('${folder.path}/song.part');
    await OfflineManager.downloadInRanges(
      Dio(),
      '${server.url}$query',
      file,
      chunkBytes: 256 * 1024,
      onProgress: progress?.add,
    );
    return file.readAsBytes();
  }

  test('downloads a song in range requests', () async {
    final server = _FileServer(1000 * 1000);
    await server.start();
    final progress = <double>[];
    final bytes = await download(
      server,
      query: '?clen=1000000',
      progress: progress,
    );
    await server.stop();
    expect(bytes, server.bytes);
    // 1 MB in 256 KB pieces, every request with a closed range
    expect(server.ranges, [
      'bytes=0-262143',
      'bytes=262144-524287',
      'bytes=524288-786431',
      'bytes=786432-999999',
    ]);
    expect(progress.last, 1.0);
  });

  test('finds the size from the first answer when the link lacks it', () async {
    final server = _FileServer(600 * 1000);
    await server.start();
    final bytes = await download(server);
    await server.stop();
    expect(bytes, server.bytes);
    expect(server.ranges.length, 3);
  });

  test('carries on where a dropped connection stopped', () async {
    final server = _FileServer(700 * 1000, dropsLeft: 2);
    await server.start();
    final bytes = await download(server, query: '?clen=700000');
    await server.stop();
    expect(bytes, server.bytes);
    // The retried request starts where the cut-off one stopped
    expect(server.ranges[1], 'bytes=131072-393215');
  });

  test('a server that ignores ranges still gives the whole file', () async {
    final server = _FileServer(500 * 1000, ignoreRanges: true);
    await server.start();
    final bytes = await download(server, query: '?clen=500000');
    await server.stop();
    expect(bytes, server.bytes);
    expect(server.ranges.length, 1);
  });

  test('a refused link fails at once instead of retrying', () async {
    final server = _FileServer(1000, status: 403);
    await server.start();
    await expectLater(download(server), throwsA(isA<DioException>()));
    await server.stop();
    expect(server.ranges.length, 1);
  });

  test('the player API answer gives the best original audio', () {
    String? pick(List<Map<String, Object?>> formats) =>
        YoutubePlayerApiService.bestAudioUrl({
          'streamingData': {'adaptiveFormats': formats},
        });
    expect(
      pick([
        {'mimeType': 'video/mp4', 'bitrate': 900000, 'url': 'video'},
        {'mimeType': 'audio/mp4', 'bitrate': 130000, 'url': 'aac'},
        {'mimeType': 'audio/webm', 'bitrate': 140000, 'url': 'opus'},
        {
          'mimeType': 'audio/webm',
          'bitrate': 150000,
          'url': 'drc',
          'isDrc': true,
        },
        {'mimeType': 'audio/webm', 'bitrate': 160000, 'signatureCipher': 's'},
      ]),
      'opus',
    );
    expect(
      pick([
        {
          'mimeType': 'audio/webm',
          'bitrate': 160000,
          'url': 'dub',
          'audioTrack': {'audioIsDefault': false},
        },
        {
          'mimeType': 'audio/webm',
          'bitrate': 140000,
          'url': 'original',
          'audioTrack': {'audioIsDefault': true},
        },
      ]),
      'original',
    );
    expect(pick([]), isNull);
    expect(YoutubePlayerApiService.bestAudioUrl({}), isNull);
  });

  test('offline downloads remember their speed', () {
    final track = MusicTrack(
      id: 'track',
      title: 'Song',
      artist: 'Artist',
      album: '',
      streamUrl: '',
      duration: const Duration(minutes: 3),
      source: TrackSource.streamFull,
    );
    final entry = OfflineEntry(
      track: track,
      path: 'offline.mp3',
      bytes: 1234,
      savedAt: DateTime(2026),
      speed: 0.8,
      keepPitch: true,
    );
    final restored = OfflineEntry.fromJson(entry.toJson());
    expect(restored.speed, 0.8);
    expect(restored.keepPitch, isTrue);
    expect(restored.track.title, 'Song');
  });
}
