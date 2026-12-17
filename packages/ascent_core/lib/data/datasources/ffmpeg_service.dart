import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Finds ffmpeg (used to convert downloads to MP3 and tag them), and fetches
/// a copy the first time it's needed if the PC doesn't have one.
class FfmpegService {
  /// LGPL build with shared libraries: the smallest Windows build that has
  /// an MP3 encoder (LAME).
  static const _downloadUrl =
      'https://github.com/BtbN/FFmpeg-Builds/releases/download/latest/'
      'ffmpeg-master-latest-win64-lgpl-shared.zip';

  String? _path;
  Future<String?>? _installing;

  Future<Directory> _installDir() async => Directory(
    p.join((await getApplicationSupportDirectory()).path, 'ffmpeg'),
  );

  /// ffmpeg.exe next to the app, in the app's data folder, or on PATH; null
  /// if there is none yet.
  Future<String?> find() async {
    if (_path != null) return _path;
    if (Platform.isAndroid) return null;
    final appDir = File(Platform.resolvedExecutable).parent.path;
    final candidates = [
      p.join(appDir, 'ffmpeg', 'ffmpeg.exe'),
      p.join(appDir, 'ffmpeg.exe'),
    ];
    try {
      candidates.add(p.join((await _installDir()).path, 'bin', 'ffmpeg.exe'));
    } catch (_) {}
    for (final candidate in candidates) {
      if (File(candidate).existsSync()) return _path = candidate;
    }
    try {
      final result = await Process.run('ffmpeg', [
        '-hide_banner',
        '-version',
      ]).timeout(const Duration(seconds: 10));
      if (result.exitCode == 0) return _path = 'ffmpeg';
    } catch (_) {}
    return null;
  }

  /// [find], downloading ffmpeg (about 75 MB, once) when it's missing.
  /// [onProgress] gets 0..1 while downloading.
  Future<String?> ensure({void Function(double progress)? onProgress}) async {
    final found = await find();
    // The download is the Windows build; other platforms go without
    if (found != null || !Platform.isWindows) return found;
    return _installing ??= _install(onProgress).whenComplete(() {
      _installing = null;
    });
  }

  Future<String?> _install(void Function(double progress)? onProgress) async {
    final dir = await _installDir();
    final zip = File('${dir.path}.zip');
    final unpacked = Directory('${dir.path}.tmp');
    try {
      await Dio().download(
        _downloadUrl,
        zip.path,
        onReceiveProgress: (received, total) {
          if (total > 0) onProgress?.call(received / total);
        },
      );
      if (unpacked.existsSync()) await unpacked.delete(recursive: true);
      await unpacked.create(recursive: true);
      // Windows 10+ ships bsdtar, which reads zip files
      final tar = p.join(
        Platform.environment['SystemRoot'] ?? r'C:\Windows',
        'System32',
        'tar.exe',
      );
      final result = await Process.run(tar, [
        '-xf',
        zip.path,
        '-C',
        unpacked.path,
      ]);
      if (result.exitCode != 0) {
        throw StateError('Unpacking failed: ${result.stderr}');
      }
      // The zip holds one folder (ffmpeg-master-...) with bin/ inside
      final root = unpacked.listSync().whereType<Directory>().firstWhere(
        (d) => File(p.join(d.path, 'bin', 'ffmpeg.exe')).existsSync(),
      );
      if (dir.existsSync()) await dir.delete(recursive: true);
      await root.rename(dir.path);
      return _path = p.join(dir.path, 'bin', 'ffmpeg.exe');
    } catch (e) {
      debugPrint('[FfmpegService] Install failed: $e');
      return null;
    } finally {
      try {
        if (zip.existsSync()) await zip.delete();
        if (unpacked.existsSync()) await unpacked.delete(recursive: true);
      } catch (_) {}
    }
  }
}
