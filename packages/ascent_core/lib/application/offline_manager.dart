import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/datasources/youtube_audio_service.dart';
import '../data/repositories/unified_music_repository.dart';
import '../domain/models/music_track.dart';

/// Turns a downloaded original into a speed-adjusted file. Platforms that
/// cannot encode audio leave this provider null.
typedef OfflineAudioProcessor = Future<String?> Function({
  required String inputPath,
  required String outputPath,
  required double speed,
  required bool keepPitch,
});

final offlineAudioProcessorProvider = Provider<OfflineAudioProcessor?>(
  (ref) => null,
);

@immutable
class OfflineEntry {
  final MusicTrack track;
  final String path;
  final int bytes;
  final DateTime savedAt;
  final bool autoCached;

  /// The speed baked into the stored file, and whether its pitch was kept.
  final double speed;
  final bool keepPitch;

  const OfflineEntry({
    required this.track,
    required this.path,
    required this.bytes,
    required this.savedAt,
    this.autoCached = false,
    this.speed = 1.0,
    this.keepPitch = false,
  });

  Map<String, Object?> toJson() => {
    'track': track.toJson(),
    'path': path,
    'bytes': bytes,
    'savedAt': savedAt.toIso8601String(),
    'autoCached': autoCached,
    'speed': speed,
    'keepPitch': keepPitch,
  };

  factory OfflineEntry.fromJson(Map<String, dynamic> json) {
    return OfflineEntry(
      track: MusicTrack.fromJson(
        Map<String, dynamic>.from(json['track'] as Map? ?? const {}),
      ),
      path: json['path'] as String? ?? '',
      bytes: (json['bytes'] as num?)?.toInt() ?? 0,
      savedAt:
          DateTime.tryParse(json['savedAt'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      autoCached: json['autoCached'] == true,
      speed: ((json['speed'] as num?)?.toDouble() ?? 1.0).clamp(0.5, 2.0),
      keepPitch: json['keepPitch'] == true,
    );
  }
}

@immutable
class OfflineState {
  final Map<String, OfflineEntry> entries;

  /// Songs being downloaded or waiting for their turn.
  final Set<String> downloading;
  final Map<String, double> progress;
  final Set<String> failed;

  const OfflineState({
    this.entries = const {},
    this.downloading = const {},
    this.progress = const {},
    this.failed = const {},
  });

  bool isDownloaded(String trackId) => entries.containsKey(trackId);
  bool isDownloading(String trackId) => downloading.contains(trackId);

  List<MusicTrack> get tracks => [
    for (final entry in entries.values) entry.track,
  ];

  int get totalBytes =>
      entries.values.fold(0, (total, entry) => total + entry.bytes);

  OfflineState copyWith({
    Map<String, OfflineEntry>? entries,
    Set<String>? downloading,
    Map<String, double>? progress,
    Set<String>? failed,
  }) {
    return OfflineState(
      entries: entries ?? this.entries,
      downloading: downloading ?? this.downloading,
      progress: progress ?? this.progress,
      failed: failed ?? this.failed,
    );
  }
}

/// Downloads full songs into app storage and prefers those files when playing.
/// Songs are only downloaded when the user asks for it.
class OfflineManager extends StateNotifier<OfflineState> {
  static const _prefEntries = 'ascent_offline_entries_v1';
  static const _prefAutoCache = 'ascent_offline_autocache';
  static const _prefPending = 'ascent_offline_pending_v1';

  /// Songs downloaded at the same time.
  static const _parallel = 3;

  /// YouTube sends a file asked for without a range at about playback speed
  /// (a 3 MB song took 99 s), but ranges of up to 10 MB at full speed (the
  /// same song in 0.1 s). yt-dlp downloads in 10 MB pieces too.
  static const _chunkBytes = 10 << 20;

  final Ref _ref;
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      // Between two pieces of data: a stalled connection is retried
      receiveTimeout: const Duration(seconds: 20),
    ),
  );
  SharedPreferences? _prefs;
  Directory? _directory;
  bool _loaded = false;
  late final Future<void> _ready;

  /// Songs waiting for a free download slot, in order.
  final List<
    ({MusicTrack track, bool autoCached, double speed, bool keepPitch})
  >
  _queue = [];

  /// Songs queued or downloading, with what completes when each finishes.
  final Map<
    String,
    ({MusicTrack track, double speed, bool keepPitch, Completer<void> done})
  >
  _pending = {};
  int _running = 0;

  /// Bumped by [clearAll], so downloads still running then are dropped.
  int _generation = 0;

  OfflineManager(this._ref) : super(const OfflineState()) {
    _ready = _load();
  }

  Future<void> _load() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      _directory = Directory(
        p.join((await getApplicationSupportDirectory()).path, 'offline'),
      );
      await _directory!.create(recursive: true);
    } catch (error) {
      debugPrint('[Offline] Downloads are unavailable here: $error');
      _loaded = true;
      return;
    }
    final raw = _prefs?.getString(_prefEntries);
    final entries = <String, OfflineEntry>{};
    final autoCached = <OfflineEntry>[];
    if (raw != null) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            if (entry.value is! Map) continue;
            final item = OfflineEntry.fromJson(
              Map<String, dynamic>.from(entry.value as Map),
            );
            if (item.autoCached) {
              autoCached.add(item);
            } else if (item.path.isNotEmpty && File(item.path).existsSync()) {
              entries[entry.key.toString()] = item;
            }
          }
        }
      } catch (error) {
        debugPrint('[Offline] Could not read downloads: $error');
      }
    }
    _loaded = true;
    state = state.copyWith(entries: {...entries, ...state.entries});

    // Older versions saved every played song automatically; those copies
    // weren't asked for, so they're removed (downloads the user chose stay)
    if (autoCached.isNotEmpty || _prefs?.containsKey(_prefAutoCache) == true) {
      for (final entry in autoCached) {
        try {
          final file = File(entry.path);
          if (await file.exists()) await file.delete();
        } catch (_) {}
      }
      await _prefs?.remove(_prefAutoCache);
      await _save();
    }

    // Downloads the app was closed in the middle of carry on
    final pending = <({MusicTrack track, double speed, bool keepPitch})>[];
    try {
      final saved = jsonDecode(_prefs?.getString(_prefPending) ?? '[]');
      for (final item in saved as List) {
        if (item is! Map) continue;
        if (item['track'] is Map) {
          pending.add((
            track: MusicTrack.fromJson(
              Map<String, dynamic>.from(item['track'] as Map),
            ),
            speed: ((item['speed'] as num?)?.toDouble() ?? 1.0).clamp(0.5, 2.0),
            keepPitch: item['keepPitch'] == true,
          ));
        } else {
          pending.add((
            track: MusicTrack.fromJson(Map<String, dynamic>.from(item)),
            speed: 1.0,
            keepPitch: false,
          ));
        }
      }
    } catch (_) {}
    if (pending.isNotEmpty) {
      for (final item in pending) {
        _enqueue(
          item.track,
          autoCached: false,
          speed: item.speed,
          keepPitch: item.keepPitch,
        );
      }
      _savePending();
      _pump();
    }
  }

  /// A playable local copy, or null when this song is not downloaded.
  MusicTrack? localTrackFor(MusicTrack track) {
    final entry = state.entries[track.id];
    if (entry == null || !File(entry.path).existsSync()) return null;
    final duration = (entry.speed - 1.0).abs() < 0.005
        ? entry.track.duration
        : Duration(
            milliseconds: (entry.track.duration.inMilliseconds / entry.speed)
                .round(),
          );
    return entry.track.copyWith(
      streamUrl: entry.path,
      source: TrackSource.localFile,
      duration: duration,
    );
  }

  /// Downloads [tracks], a few at a time. Completes once each has finished
  /// or failed, with how many of them aren't downloaded.
  Future<int> downloadAll(
    List<MusicTrack> tracks, {
    bool autoCached = false,
    double speed = 1.0,
    bool keepPitch = false,
  }) async {
    final waiting = <Future<void>>[];
    var added = false;
    for (final track in tracks) {
      final future = _enqueue(
        track,
        autoCached: autoCached,
        speed: speed,
        keepPitch: keepPitch,
      );
      if (future == null) continue;
      waiting.add(future);
      added = true;
    }
    if (added) {
      _savePending();
      _pump();
    }
    await Future.wait(waiting);
    return {
      for (final track in tracks)
        if (!state.isDownloaded(track.id)) track.id,
    }.length;
  }

  /// Queues one song. Returns null when it is already stored with the same
  /// speed and pitch mode.
  Future<void>? _enqueue(
    MusicTrack track, {
    required bool autoCached,
    required double speed,
    required bool keepPitch,
  }) {
    final clamped = speed.clamp(0.5, 2.0);
    final existing = state.entries[track.id];
    if (existing != null &&
        (existing.speed - clamped).abs() < 0.005 &&
        existing.keepPitch == keepPitch &&
        File(existing.path).existsSync()) {
      return null;
    }
    final pending = _pending[track.id];
    if (pending != null) return pending.done.future;

    final done = Completer<void>();
    _pending[track.id] = (
      track: track,
      speed: clamped,
      keepPitch: keepPitch,
      done: done,
    );
    _queue.add((
      track: track,
      autoCached: autoCached,
      speed: clamped,
      keepPitch: keepPitch,
    ));
    state = state.copyWith(
      downloading: {...state.downloading, track.id},
      failed: {...state.failed}..remove(track.id),
      progress: {...state.progress, track.id: 0},
    );
    return done.future;
  }

  Future<void> downloadTrack(
    MusicTrack track, {
    bool autoCached = false,
    double speed = 1.0,
    bool keepPitch = false,
  }) => downloadAll(
    [track],
    autoCached: autoCached,
    speed: speed,
    keepPitch: keepPitch,
  );

  void _pump() {
    while (_running < _parallel && _queue.isNotEmpty) {
      final next = _queue.removeAt(0);
      final generation = _generation;
      _running++;
      _download(
        next.track,
        next.autoCached,
        next.speed,
        next.keepPitch,
        generation,
      ).whenComplete(() {
        _running--;
        if (generation == _generation) {
          _pending.remove(next.track.id)?.done.complete();
          _savePending();
        }
        _pump();
      });
    }
  }

  Future<void> _download(
    MusicTrack track,
    bool autoCached,
    double speed,
    bool keepPitch,
    int generation,
  ) async {
    await _ready;
    final directory = _directory;
    final id = track.id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final partial = directory == null
        ? null
        : File(p.join(directory.path, '$id.part'));
    File? rawTarget;
    final repository = _ref.read(musicRepositoryProvider);
    try {
      if (directory == null || partial == null) {
        throw StateError('No download folder');
      }
      await directory.create(recursive: true);
      Object? lastError;
      MusicTrack? lastSource;
      // A failed attempt looks the song up again: its link may have expired,
      // or be one YouTube cuts off
      for (var attempt = 0; attempt < 3; attempt++) {
        if (generation != _generation) return;
        try {
          if (lastSource != null) repository.forgetStream(lastSource);
          final source = track.source == TrackSource.localFile
              ? track
              : await repository.findFullStreamForTrack(track) ?? track;
          lastSource = source;
          if (!source.streamUrl.startsWith('http')) {
            throw StateError('No downloadable stream');
          }
          final isPreview =
              (source.source == TrackSource.deezerPreview ||
                  source.source == TrackSource.itunesPreview) &&
              YoutubeAudioService.youtubeVideoIdOf(source) == null;
          if (isPreview) {
            lastError = StateError('Only a 30-second preview was found');
            break;
          }

          await downloadInRanges(
            _dio,
            source.streamUrl,
            partial,
            onProgress: (fraction) {
              if (!state.isDownloading(track.id)) return;
              state = state.copyWith(
                progress: {...state.progress, track.id: fraction},
              );
            },
          );
          final bytes = await partial.length();
          if (bytes < 1024) throw StateError('Download was empty');
          if (generation != _generation) return;
          rawTarget = File(
            p.join(directory.path, '$id.raw.${_extensionOf(source.streamUrl)}'),
          );
          if (await rawTarget.exists()) await rawTarget.delete();
          await partial.rename(rawTarget.path);

          File target;
          if ((speed - 1.0).abs() < 0.005) {
            target = File(
              p.join(directory.path, '$id.${_extensionOf(source.streamUrl)}'),
            );
            if (await target.exists()) await target.delete();
            await rawTarget.rename(target.path);
          } else {
            final processor = _ref.read(offlineAudioProcessorProvider);
            if (processor == null) {
              throw StateError(
                'Downloading at a different speed is not available here',
              );
            }
            state = state.copyWith(
              progress: {...state.progress, track.id: 1.0},
            );
            final processedPath = p.join(
              directory.path,
              '$id-${_speedTag(speed)}.mp3',
            );
            final processed = File(processedPath);
            if (await processed.exists()) await processed.delete();
            final result = await processor(
              inputPath: rawTarget.path,
              outputPath: processedPath,
              speed: speed,
              keepPitch: keepPitch,
            );
            if (result == null ||
                !File(result).existsSync() ||
                await File(result).length() < 1024) {
              throw StateError('Could not change the speed of this song');
            }
            target = File(result);
          }
          if (generation != _generation) {
            try {
              if (await target.exists()) await target.delete();
            } catch (_) {}
            return;
          }
          final finalBytes = await target.length();
          final old = state.entries[track.id];
          final entry = OfflineEntry(
            track: track.copyWith(
              duration: source.duration > Duration.zero
                  ? source.duration
                  : track.duration,
              extraMetadata: source.extraMetadata,
            ),
            path: target.path,
            bytes: finalBytes,
            savedAt: DateTime.now(),
            autoCached: autoCached,
            speed: speed,
            keepPitch: keepPitch,
          );
          state = state.copyWith(
            entries: {...state.entries, track.id: entry},
            downloading: {...state.downloading}..remove(track.id),
            progress: {...state.progress}..remove(track.id),
          );
          if (old != null && old.path != target.path) {
            try {
              final oldFile = File(old.path);
              if (await oldFile.exists()) await oldFile.delete();
            } catch (_) {}
          }
          await _save();
          return;
        } catch (error) {
          lastError = error;
          debugPrint(
            '[Offline] ${track.title}: attempt ${attempt + 1} failed: $error',
          );
        }
      }
      throw lastError ?? StateError('Download failed');
    } catch (error) {
      debugPrint('[Offline] Download failed for ${track.title}: $error');
      if (generation != _generation) return;
      state = state.copyWith(
        downloading: {...state.downloading}..remove(track.id),
        progress: {...state.progress}..remove(track.id),
        failed: {...state.failed, track.id},
      );
    } finally {
      try {
        if (partial != null && await partial.exists()) await partial.delete();
        if (rawTarget != null && await rawTarget.exists()) {
          await rawTarget.delete();
        }
      } catch (_) {}
    }
  }

  static String _speedTag(double speed) =>
      '${speed.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '')}x';

  /// Downloads [url] into [file] in ranges of [chunkBytes]. A range that
  /// stalls or breaks off is asked for again from where it stopped.
  /// [onProgress] gets the share done, once per percent.
  static Future<void> downloadInRanges(
    Dio dio,
    String url,
    File file, {
    void Function(double fraction)? onProgress,
    int chunkBytes = _chunkBytes,
  }) async {
    var total = int.tryParse(Uri.tryParse(url)?.queryParameters['clen'] ?? '');
    var received = 0;
    var failures = 0;
    var lastPercent = -1;
    final sink = file.openWrite();
    try {
      while (total == null || received < total) {
        final end = total == null
            ? received + chunkBytes - 1
            : math.min(received + chunkBytes, total) - 1;
        final before = received;
        try {
          final response = await dio.get<ResponseBody>(
            url,
            options: Options(
              responseType: ResponseType.stream,
              headers: {HttpHeaders.rangeHeader: 'bytes=$received-$end'},
            ),
          );
          final whole = response.statusCode == HttpStatus.ok;
          if (whole && received > 0) {
            throw StateError('The server ignored the range');
          }
          total ??= _totalSize(response);
          await for (final data in response.data!.stream) {
            sink.add(data);
            received += data.length;
            final size = total;
            if (onProgress == null || size == null || size <= 0) continue;
            final percent = received * 100 ~/ size;
            if (percent == lastPercent) continue;
            lastPercent = percent;
            onProgress(received / size);
          }
          // All of it at once, or the last (short) piece of a file whose
          // size wasn't given
          if (whole || (total == null && received <= end)) break;
          if (received == before) throw StateError('No data received');
          failures = 0;
        } on Exception catch (error) {
          // A link YouTube refuses (expired or blocked) won't start working;
          // a dropped or stalled connection is picked up where it stopped
          final status = error is DioException
              ? error.response?.statusCode ?? 0
              : 0;
          if (status >= 400 && status < 500 && status != 408 && status != 429) {
            rethrow;
          }
          if (++failures >= 4) rethrow;
          await Future<void>.delayed(Duration(seconds: failures));
        }
      }
    } finally {
      await sink.close();
    }
    if (total != null && received != total) {
      throw StateError('Got $received of $total bytes');
    }
  }

  /// The file's full size: from the Content-Range of a range answer, or the
  /// Content-Length of a whole-file one.
  static int? _totalSize(Response<ResponseBody> response) {
    final range = response.headers.value(HttpHeaders.contentRangeHeader);
    final match = RegExp(r'/(\d+)$').firstMatch(range ?? '');
    if (match != null) return int.parse(match.group(1)!);
    if (response.statusCode != HttpStatus.ok) return null;
    return int.tryParse(
      response.headers.value(HttpHeaders.contentLengthHeader) ?? '',
    );
  }

  static String _extensionOf(String url) {
    final uri = Uri.tryParse(url);
    // YouTube links name their format in the "mime" parameter
    final mime = uri?.queryParameters['mime'] ?? '';
    if (mime.contains('webm')) return 'webm';
    if (mime.contains('mp4')) return 'm4a';
    final path = uri?.path.toLowerCase() ?? '';
    for (final extension in ['m4a', 'mp3', 'webm', 'opus', 'ogg', 'aac']) {
      if (path.endsWith('.$extension')) return extension;
    }
    return 'm4a';
  }

  /// Remembers the songs still to download, so they carry on after a restart.
  void _savePending() {
    if (!_loaded) return;
    if (_pending.isEmpty) {
      _prefs?.remove(_prefPending);
      return;
    }
    _prefs?.setString(
      _prefPending,
      jsonEncode([
        for (final item in _pending.values)
          {
            'track': item.track.toJson(),
            'speed': item.speed,
            'keepPitch': item.keepPitch,
          },
      ]),
    );
  }

  Future<void> remove(MusicTrack track) async {
    final entry = state.entries[track.id];
    if (entry == null) return;
    final updated = {...state.entries}..remove(track.id);
    state = state.copyWith(
      entries: updated,
      failed: {...state.failed}..remove(track.id),
    );
    try {
      final file = File(entry.path);
      if (await file.exists()) await file.delete();
    } catch (error) {
      debugPrint('[Offline] Could not delete file: $error');
    }
    await _save();
  }

  Future<void> clearAll() async {
    final entries = state.entries.values.toList();
    // Stops the queue; downloads still running are thrown away when done
    _generation++;
    _queue.clear();
    for (final item in _pending.values) {
      item.done.complete();
    }
    _pending.clear();
    _savePending();
    state = state.copyWith(
      entries: const {},
      downloading: const {},
      progress: const {},
      failed: const {},
    );
    for (final entry in entries) {
      try {
        final file = File(entry.path);
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
    await _save();
  }

  Future<void> _save() async {
    if (!_loaded) return;
    await _prefs?.setString(
      _prefEntries,
      jsonEncode({
        for (final entry in state.entries.entries)
          entry.key: entry.value.toJson(),
      }),
    );
  }
}

final offlineManagerProvider =
    StateNotifierProvider<OfflineManager, OfflineState>(
      (ref) => OfflineManager(ref),
    );
