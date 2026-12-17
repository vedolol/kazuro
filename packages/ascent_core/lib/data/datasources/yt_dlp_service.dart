import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Resolves YouTube audio URLs with yt-dlp.
///
/// YouTube cuts off streams for clients without a proof-of-origin token after
/// ~1MB; yt-dlp keeps up with those changes. On Windows it is the yt-dlp
/// command-line tool; on Android it runs inside the app through
/// youtubedl-android (bundled Python), see MainActivity.kt.
class YtDlpService {
  static const _channel = MethodChannel('ascent/ytdlp');

  /// Command + leading args that launch yt-dlp, found on first use.
  List<String>? _command;
  bool _searched = false;

  Future<List<String>?> _findCommand() async {
    if (_searched) return _command;
    _searched = true;

    // Prefer the copy shipped next to the app, so it works without Python:
    // the folder build (faster to start), or an older single-file one
    final appDir = File(Platform.resolvedExecutable).parent.path;
    final sep = Platform.pathSeparator;
    for (final bundled in [
      '$appDir${sep}yt-dlp${sep}yt-dlp.exe',
      '$appDir${sep}yt-dlp.exe',
    ]) {
      if (File(bundled).existsSync()) {
        _selfUpdate(bundled);
        return _command = [bundled];
      }
    }

    for (final candidate in [
      ['yt-dlp'],
      ['python', '-m', 'yt_dlp'],
      ['py', '-m', 'yt_dlp'],
    ]) {
      try {
        final result = await Process.run(candidate.first, [
          ...candidate.skip(1),
          '--version',
        ]).timeout(const Duration(seconds: 10));
        if (result.exitCode == 0) {
          debugPrint(
            '[YtDlpService] Using ${candidate.join(' ')} ${(result.stdout as String).trim()}',
          );
          return _command = candidate;
        }
      } catch (_) {}
    }
    debugPrint(
      '[YtDlpService] yt-dlp not found; install it with "pip install yt-dlp"',
    );
    return null;
  }

  bool get isAvailable => Platform.isAndroid || _command != null;

  /// Command + leading args that launch yt-dlp, or null if it isn't
  /// installed (Windows downloads run it themselves).
  Future<List<String>?> command() async =>
      Platform.isAndroid ? null : _findCommand();

  /// Runs yt-dlp with [args]. Android needs longer: the first call also
  /// unpacks Python (a few seconds, once per install).
  Future<({int exitCode, String out, String err})?> _run(
    List<String> args,
    Duration timeout,
  ) async {
    if (Platform.isAndroid) {
      _startAndroidUpdate();
      try {
        final result = await _channel
            .invokeMapMethod<String, Object?>('run', {'args': args})
            .timeout(timeout * 2);
        if (result == null) return null;
        return (
          exitCode: (result['exitCode'] as int?) ?? 1,
          out: (result['out'] as String?) ?? '',
          err: (result['err'] as String?) ?? '',
        );
      } catch (e) {
        debugPrint('[YtDlpService] yt-dlp failed: $e');
        return null;
      }
    }
    final command = await _findCommand();
    if (command == null) return null;
    try {
      final result = await Process.run(command.first, [
        ...command.skip(1),
        ...args,
      ]).timeout(timeout);
      return (
        exitCode: result.exitCode,
        out: result.stdout as String,
        err: result.stderr as String,
      );
    } catch (e) {
      debugPrint('[YtDlpService] yt-dlp failed: $e');
      return null;
    }
  }

  /// Runs yt-dlp once right after launch. The first start is slow (on
  /// Windows its files are scanned by antivirus, on Android Python is
  /// unpacked); doing it here keeps that out of the first song played.
  Future<void> warmUp() async {
    await _run(['--version'], const Duration(seconds: 30));
  }

  /// Updates yt-dlp right away (after YouTube broke playback), at most once
  /// every 10 minutes. True if it ran.
  Future<bool> updateNow() async {
    final last = _lastForcedUpdate;
    if (last != null &&
        DateTime.now().difference(last) < const Duration(minutes: 10)) {
      return false;
    }
    _lastForcedUpdate = DateTime.now();
    try {
      if (Platform.isAndroid) {
        final status = await _channel
            .invokeMethod<String>('update')
            .timeout(const Duration(minutes: 2));
        debugPrint('[YtDlpService] Update: $status');
        return true;
      }
      final command = await _findCommand();
      if (command == null || command.length != 1) return false;
      final result = await Process.run(command.first, [
        '-U',
      ]).timeout(const Duration(minutes: 2));
      debugPrint('[YtDlpService] Update: ${(result.stdout as String).trim()}');
      return result.exitCode == 0;
    } catch (e) {
      debugPrint('[YtDlpService] Update failed: $e');
      return false;
    }
  }

  static DateTime? _lastForcedUpdate;

  /// YouTube changes often and old yt-dlp versions stop working, so the
  /// bundled copy updates itself in the background (at most once a day).
  /// It waits a couple of minutes: updating replaces yt-dlp's files, which
  /// made lookups running at the same moment fail right after launch.
  static bool _updateScheduled = false;

  void _selfUpdate(String exe) {
    if (_updateScheduled) return;
    _updateScheduled = true;
    final stamp = File('$exe.updated');
    if (stamp.existsSync() &&
        DateTime.now().difference(stamp.lastModifiedSync()) <
            const Duration(days: 1))
      return;
    Timer(const Duration(minutes: 2), () => _runUpdate(exe, stamp));
  }

  void _runUpdate(String exe, File stamp) {
    Process.run(exe, ['-U'])
        .then((result) {
          debugPrint(
            '[YtDlpService] Update: ${(result.stdout as String).trim().split('\n').last}',
          );
          try {
            stamp.writeAsStringSync(DateTime.now().toIso8601String());
          } catch (_) {}
        })
        .catchError((Object e) {
          debugPrint('[YtDlpService] Update failed: $e');
        });
  }

  /// On Android the once-a-day check is tracked on the Kotlin side.
  void _startAndroidUpdate() {
    if (_updateScheduled) return;
    _updateScheduled = true;
    Timer(const Duration(minutes: 2), () {
      _channel
          .invokeMethod<String>('update')
          .then((status) => debugPrint('[YtDlpService] Update: $status'))
          .catchError((Object e) {
            debugPrint('[YtDlpService] Update failed: $e');
            return null;
          });
    });
  }

  /// Finds the official YouTube Music upload of a song and its audio URL.
  ///
  /// Searching YouTube Music's "Songs" shelf for an ISRC returns that exact
  /// recording first. Only the first result is considered, and it must match
  /// [title] and be within [tolerance] of [duration]; anything else (clean
  /// edits, sped-up uploads, other songs) is rejected.
  Future<({String videoId, String url, Duration duration})?> findSong({
    required String query,
    required String title,
    required Duration duration,
    Duration tolerance = const Duration(seconds: 3),
  }) async {
    final result = await _run([
      '--playlist-end',
      '1',
      '-f',
      'bestaudio',
      '--no-warnings',
      '--print',
      '%(id)s\t%(title)s\t%(duration)s',
      '--print',
      'urls',
      'https://music.youtube.com/search?q=${Uri.encodeQueryComponent(query)}#songs',
    ], const Duration(seconds: 30));
    if (result == null || result.exitCode != 0) return null;

    final lines = result.out
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();
    final info = lines
        .firstWhere((l) => l.contains('\t'), orElse: () => '')
        .split('\t');
    final url = lines.lastWhere((l) => l.startsWith('http'), orElse: () => '');
    if (info.length < 3 || url.isEmpty) return null;

    final found = Duration(seconds: int.tryParse(info[2]) ?? -999);
    if ((found - duration).abs() > tolerance) {
      debugPrint(
        '[YtDlpService] "$query": length ${info[2]}s != ${duration.inSeconds}s, rejected',
      );
      return null;
    }
    if (normalizeTitle(info[1]) != normalizeTitle(title) &&
        !normalizeTitle(info[1]).startsWith(normalizeTitle(title))) {
      debugPrint(
        '[YtDlpService] "$query": title "${info[1]}" != "$title", rejected',
      );
      return null;
    }
    return (videoId: info[0], url: url, duration: found);
  }

  static String normalizeTitle(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'\s*[\(\[].*?[\)\]]'), '')
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .trim();

  /// The songs in a YouTube / YouTube Music playlist (without resolving
  /// each video, so it's quick), or null if it can't be read.
  Future<
    ({
      String name,
      List<({String id, String title, String uploader, Duration duration})>
      entries,
    })?
  >
  playlistEntries(String url) async {
    final result = await _run([
      '--flat-playlist',
      '--no-warnings',
      '--print',
      '%(playlist_title)s\t%(id)s\t%(title)s\t%(uploader)s\t%(duration)s',
      url,
    ], const Duration(seconds: 120));
    if (result == null || result.exitCode != 0) return null;
    return parsePlaylistOutput(result.out);
  }

  @visibleForTesting
  static ({
    String name,
    List<({String id, String title, String uploader, Duration duration})>
    entries,
  })
  parsePlaylistOutput(String out) {
    String clean(String v) => v == 'NA' ? '' : v;
    var name = '';
    final entries =
        <({String id, String title, String uploader, Duration duration})>[];
    for (final line in out.split('\n')) {
      final parts = line.trimRight().split('\t');
      if (parts.length < 5 || parts[1].length != 11) continue;
      if (name.isEmpty) name = clean(parts[0]);
      entries.add((
        id: parts[1],
        title: clean(parts[2]),
        uploader: clean(parts[3]),
        duration: Duration(seconds: (double.tryParse(parts[4]) ?? 0).round()),
      ));
    }
    return (name: name, entries: entries);
  }

  /// Direct URL of the best audio-only stream for [videoId], or null. With
  /// [playerClient] (e.g. 'tv', 'ios', 'mweb') yt-dlp asks YouTube as that
  /// app, which still works when YouTube blocks the default ones.
  Future<String?> getAudioUrl(String videoId, {String? playerClient}) async {
    final result = await _run([
      '-f',
      'bestaudio',
      '--get-url',
      '--no-playlist',
      '--no-warnings',
      if (playerClient != null) ...[
        '--extractor-args',
        'youtube:player_client=$playerClient',
      ],
      'https://www.youtube.com/watch?v=$videoId',
    ], const Duration(seconds: 25));
    if (result == null || result.exitCode != 0) {
      if (result != null)
        debugPrint('[YtDlpService] $videoId failed: ${result.err.trim()}');
      return null;
    }
    final url = result.out
        .split('\n')
        .map((l) => l.trim())
        .lastWhere((l) => l.startsWith('http'), orElse: () => '');
    return url.isEmpty ? null : url;
  }
}
