import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ascent_core/data/datasources/ffmpeg_service.dart';
import 'package:ascent_core/data/datasources/youtube_audio_service.dart';
import 'package:ascent_core/data/datasources/yt_dlp_service.dart';
import 'package:ascent_core/data/repositories/unified_music_repository.dart';
import 'package:ascent_core/domain/models/music_track.dart';

enum DownloadFormat {
  /// MP3 (VBR ~245 kbps), plays everywhere.
  mp3,

  /// The audio exactly as YouTube serves it (Opus or AAC), no re-encoding.
  original,
}

enum DownloadStage {
  finding,
  preparingConverter,
  downloading,
  converting,
  done,
  failed,
}

@immutable
class DownloadJob {
  final MusicTrack track;
  final DownloadFormat format;
  final DownloadStage stage;

  /// Playback speed baked into the saved file (1.0 is untouched).
  final double speed;

  /// Keep the pitch when baking a non-1× speed.
  final bool keepPitch;

  /// 0..1 during [DownloadStage.downloading] and
  /// [DownloadStage.preparingConverter]; null when unknown.
  final double? progress;

  /// Where the song was saved, once done.
  final String? path;
  final String? error;

  /// When it finished (or was started, while running).
  final DateTime at;

  /// The folder it was saved to (for retrying).
  final String folder;

  DownloadJob({
    required this.track,
    required this.format,
    required this.stage,
    this.speed = 1.0,
    this.keepPitch = false,
    this.progress,
    this.path,
    this.error,
    DateTime? at,
    this.folder = '',
  }) : at = at ?? DateTime.now();

  Map<String, Object?> toJson() => {
    'track': track.toJson(),
    'format': format.name,
    'speed': speed,
    'keepPitch': keepPitch,
    'path': path,
    'at': at.toIso8601String(),
    'folder': folder,
  };

  static DownloadJob? fromJson(Map<String, dynamic> json) {
    try {
      return DownloadJob(
        track: MusicTrack.fromJson(
          Map<String, dynamic>.from(json['track'] as Map),
        ),
        format:
            DownloadFormat.values.asNameMap()[json['format']] ??
            DownloadFormat.mp3,
        speed: ((json['speed'] as num?)?.toDouble() ?? 1.0).clamp(0.5, 2.0),
        keepPitch: json['keepPitch'] == true,
        stage: DownloadStage.done,
        path: json['path'] as String?,
        at: DateTime.tryParse(json['at'] as String? ?? ''),
        folder: json['folder'] as String? ?? '',
      );
    } catch (_) {
      return null;
    }
  }

  bool get isActive =>
      stage != DownloadStage.done && stage != DownloadStage.failed;

  DownloadJob copyWith({
    DownloadStage? stage,
    double? progress,
    String? path,
    String? error,
  }) {
    return DownloadJob(
      track: track,
      format: format,
      speed: speed,
      keepPitch: keepPitch,
      stage: stage ?? this.stage,
      progress: progress,
      path: path ?? this.path,
      error: error ?? this.error,
      at: stage == DownloadStage.done ? DateTime.now() : at,
      folder: folder,
    );
  }
}

@immutable
class DownloadState {
  /// Downloads started this session, by track id (the latest per song).
  final Map<String, DownloadJob> jobs;

  /// The folder songs are saved to (picked by the user, remembered).
  final String? folder;
  final DownloadFormat format;

  /// Remembered speed and pitch mode for the next download.
  final double speed;
  final bool keepPitch;

  const DownloadState({
    this.jobs = const {},
    this.folder,
    this.format = DownloadFormat.mp3,
    this.speed = 1.0,
    this.keepPitch = false,
  });

  DownloadJob? jobFor(String trackId) => jobs[trackId];

  DownloadState copyWith({
    Map<String, DownloadJob>? jobs,
    String? folder,
    DownloadFormat? format,
    double? speed,
    bool? keepPitch,
  }) {
    return DownloadState(
      jobs: jobs ?? this.jobs,
      folder: folder ?? this.folder,
      format: format ?? this.format,
      speed: speed ?? this.speed,
      keepPitch: keepPitch ?? this.keepPitch,
    );
  }
}

/// Saves songs to a folder on the PC, only when the user asks for it
/// (the download button or "Download" in a song's menu).
class DownloadController extends StateNotifier<DownloadState> {
  static const _prefFolder = 'ascent_download_folder';
  static const _prefFormat = 'ascent_download_format';
  static const _prefSpeed = 'ascent_download_speed';
  static const _prefKeepPitch = 'ascent_download_keep_pitch';
  static const _prefHistory = 'ascent_download_history_v1';

  final Ref _ref;
  final YtDlpService _ytDlp = YtDlpService();
  final FfmpegService _ffmpeg = FfmpegService();
  final Dio _dio = Dio();
  SharedPreferences? _prefs;

  DownloadController(this._ref) : super(const DownloadState()) {
    _load();
  }

  Future<void> _load() async {
    final prefs = _prefs = await SharedPreferences.getInstance();
    // Finished downloads from earlier runs whose files are still there
    final history = <String, DownloadJob>{};
    try {
      for (final item
          in jsonDecode(prefs.getString(_prefHistory) ?? '[]') as List) {
        final job = item is Map
            ? DownloadJob.fromJson(Map<String, dynamic>.from(item))
            : null;
        if (job?.path != null && File(job!.path!).existsSync()) {
          history[job.track.id] = job;
        }
      }
    } catch (_) {}
    state = state.copyWith(
      jobs: {...history, ...state.jobs},
      folder: prefs.getString(_prefFolder) ?? defaultFolder(),
      format:
          DownloadFormat.values.asNameMap()[prefs.getString(_prefFormat)] ??
          DownloadFormat.mp3,
      speed: (prefs.getDouble(_prefSpeed) ?? 1.0).clamp(0.5, 2.0),
      keepPitch: prefs.getBool(_prefKeepPitch) ?? false,
    );
  }

  /// Music\ascent.music in the user's profile.
  static String? defaultFolder() {
    final home = Platform.environment['USERPROFILE'];
    return home == null ? null : p.join(home, 'Music', 'ascent.music');
  }

  /// The downloaded file of [track] as a playable local track, or null.
  MusicTrack? localCopyOf(MusicTrack track) {
    final job = state.jobs[track.id];
    final path = job?.path;
    if (job?.stage != DownloadStage.done ||
        path == null ||
        !File(path).existsSync()) {
      return null;
    }
    return track.copyWith(streamUrl: path, source: TrackSource.localFile);
  }

  /// Whether ffmpeg is already there (otherwise the first MP3 download
  /// fetches it).
  Future<bool> hasConverter() async => await _ffmpeg.find() != null;

  /// Downloads [track] into [folder] as [format], remembering both as the
  /// choice for next time.
  Future<void> download(
    MusicTrack track, {
    required DownloadFormat format,
    required String folder,
    double speed = 1.0,
    bool keepPitch = false,
  }) async {
    if (state.jobs[track.id]?.isActive == true) return;
    final clamped = speed.clamp(0.5, 2.0);
    final isSpeedChanged = (clamped - 1.0).abs() >= 0.005;
    // A changed speed always needs an encoder; MP3 is the safe container.
    final effectiveFormat = isSpeedChanged ? DownloadFormat.mp3 : format;
    state = state.copyWith(
      folder: folder,
      format: format,
      speed: clamped,
      keepPitch: keepPitch,
    );
    unawaited(_prefs?.setString(_prefFolder, folder));
    unawaited(_prefs?.setString(_prefFormat, format.name));
    unawaited(_prefs?.setDouble(_prefSpeed, clamped));
    unawaited(_prefs?.setBool(_prefKeepPitch, keepPitch));

    _update(
      track.id,
      DownloadJob(
        track: track,
        format: effectiveFormat,
        speed: clamped,
        keepPitch: keepPitch,
        stage: DownloadStage.finding,
        folder: folder,
      ),
    );
    final speedFilter = !isSpeedChanged
        ? null
        : keepPitch
        ? 'atempo=${clamped.toStringAsFixed(4)}'
        : 'aresample=48000,asetrate=${(48000 * clamped).round()},aresample=48000';
    Directory? work;
    try {
      await Directory(folder).create(recursive: true);
      work = await Directory.systemTemp.createTemp('ascent_download');

      // MP3 needs ffmpeg; fetch it first so a failure shows up right away
      String? ffmpeg = await _ffmpeg.find();
      if (effectiveFormat == DownloadFormat.mp3 && ffmpeg == null) {
        _set(track.id, DownloadStage.preparingConverter, progress: 0);
        ffmpeg = await _ffmpeg.ensure(
          onProgress: (v) =>
              _set(track.id, DownloadStage.preparingConverter, progress: v),
        );
        if (ffmpeg == null) {
          throw const _DownloadError(
            "Couldn't get the MP3 converter. Check your connection",
          );
        }
      }

      _set(track.id, DownloadStage.finding);
      final audio = await _fetchAudio(track, work);
      final art = await _fetchArt(track, work);

      final name = _fileName(track, speed: clamped);
      final String target;
      if (effectiveFormat == DownloadFormat.mp3) {
        _set(track.id, DownloadStage.converting);
        target = _uniquePath(folder, name, 'mp3');
        await _ffmpegRun(ffmpeg!, [
          '-i',
          audio.path,
          if (art != null) ...['-i', art.path],
          '-map',
          '0:a',
          if (art != null) ...[
            '-map',
            '1:v',
            '-c:v',
            'mjpeg',
            '-disposition:v',
            'attached_pic',
          ],
          if (speedFilter != null) ...['-af', speedFilter],
          '-c:a',
          'libmp3lame',
          '-q:a',
          '0',
          '-id3v2_version',
          '3',
          ..._tags(track),
          target,
        ]);
      } else {
        final ext = _originalExtension(audio.path);
        target = _uniquePath(folder, name, ext);
        if (ffmpeg != null) {
          // Same audio, just put in a standard container with the song's tags
          _set(track.id, DownloadStage.converting);
          await _ffmpegRun(ffmpeg, [
            '-i',
            audio.path,
            '-map',
            '0:a',
            '-c',
            'copy',
            ..._tags(track),
            target,
          ]);
        } else {
          await audio.copy(target);
        }
      }

      if (!File(target).existsSync() || File(target).lengthSync() < 1024) {
        throw const _DownloadError('The saved file was empty');
      }
      _update(
        track.id,
        state.jobs[track.id]!.copyWith(stage: DownloadStage.done, path: target),
      );
      _saveHistory();
    } catch (e) {
      debugPrint('[Downloads] ${track.title} failed: $e');
      _update(
        track.id,
        state.jobs[track.id]!.copyWith(
          stage: DownloadStage.failed,
          error: e is _DownloadError
              ? e.message
              : "Couldn't download this song",
        ),
      );
    } finally {
      try {
        await work?.delete(recursive: true);
      } catch (_) {}
    }
  }

  /// Gets the song's full audio into [work].
  Future<File> _fetchAudio(MusicTrack track, Directory work) async {
    if (track.source == TrackSource.localFile) {
      final path =
          track.localFilePath ?? Uri.parse(track.streamUrl).toFilePath();
      return File(path);
    }

    var videoId = YoutubeAudioService.youtubeVideoIdOf(track);
    MusicTrack? resolved;
    if (videoId == null) {
      // A catalog song: find its recording, the same one playback uses
      resolved = await _ref
          .read(musicRepositoryProvider)
          .findFullStreamForTrack(track);
      if (resolved == null) {
        throw const _DownloadError("This song isn't available to download");
      }
      videoId = YoutubeAudioService.youtubeVideoIdOf(resolved);
      if (videoId == null && _isPreview(resolved)) {
        throw const _DownloadError(
          'Only a 30-second preview of this song is available',
        );
      }
    }

    _set(track.id, DownloadStage.downloading, progress: 0);
    if (videoId != null) return _downloadWithYtDlp(track.id, videoId, work);

    // Audius and other direct streams
    final url = resolved?.streamUrl ?? track.streamUrl;
    final file = File(p.join(work.path, 'audio.${_urlExtension(url)}'));
    await _dio.download(
      url,
      file.path,
      onReceiveProgress: (received, total) {
        if (total > 0) {
          _set(track.id, DownloadStage.downloading, progress: received / total);
        }
      },
    );
    return file;
  }

  /// yt-dlp downloads YouTube audio in chunks, which YouTube doesn't throttle
  /// or cut off the way it does a plain request for the whole file.
  Future<File> _downloadWithYtDlp(
    String trackId,
    String videoId,
    Directory work,
  ) async {
    final command = await _ytDlp.command();
    if (command == null) {
      throw const _DownloadError(
        'yt-dlp is missing, so songs can\'t be downloaded',
      );
    }
    final process = await Process.start(command.first, [
      ...command.skip(1),
      '-f',
      'bestaudio',
      '--no-playlist',
      '--no-warnings',
      '--no-part',
      '--newline',
      '--progress-template',
      'download:%(progress.downloaded_bytes)s/%(progress.total_bytes,progress.total_bytes_estimate)s',
      '-o',
      p.join(work.path, 'audio.%(ext)s'),
      'https://www.youtube.com/watch?v=$videoId',
    ]);
    final errors = StringBuffer();
    process.stderr
        .transform(const SystemEncoding().decoder)
        .listen(errors.write);
    await process.stdout
        .transform(const SystemEncoding().decoder)
        .transform(const LineSplitter())
        .forEach((line) {
          final parts = line.trim().split('/');
          if (parts.length != 2) return;
          final done = double.tryParse(parts[0]);
          final total = double.tryParse(parts[1]);
          if (done != null && total != null && total > 0) {
            _set(trackId, DownloadStage.downloading, progress: done / total);
          }
        });
    final exitCode = await process.exitCode.timeout(
      const Duration(minutes: 10),
      onTimeout: () {
        process.kill();
        return -1;
      },
    );
    final files = work
        .listSync()
        .whereType<File>()
        .where((f) => p.basename(f.path).startsWith('audio.'))
        .toList();
    if (exitCode != 0 || files.isEmpty) {
      debugPrint('[Downloads] yt-dlp $videoId: ${errors.toString().trim()}');
      throw const _DownloadError(
        "YouTube didn't let this song download, try again",
      );
    }
    return files.first;
  }

  /// The cover image, for embedding in the file (optional).
  Future<File?> _fetchArt(MusicTrack track, Directory work) async {
    final url = track.artUrl;
    if (url == null || !url.startsWith('http')) return null;
    try {
      final file = File(p.join(work.path, 'cover.jpg'));
      await _dio.download(url, file.path);
      return file.lengthSync() > 0 ? file : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _ffmpegRun(String ffmpeg, List<String> args) async {
    final result = await Process.run(ffmpeg, [
      '-hide_banner',
      '-loglevel',
      'error',
      '-y',
      ...args,
    ]).timeout(const Duration(minutes: 5));
    if (result.exitCode != 0) {
      debugPrint('[Downloads] ffmpeg: ${result.stderr}');
      throw const _DownloadError("Couldn't convert this song");
    }
  }

  static List<String> _tags(MusicTrack track) => [
    '-metadata',
    'title=${track.title}',
    '-metadata',
    'artist=${track.artist}',
    if (track.album.isNotEmpty) ...['-metadata', 'album=${track.album}'],
  ];

  static bool _isPreview(MusicTrack track) =>
      track.source == TrackSource.deezerPreview ||
      track.source == TrackSource.itunesPreview;

  /// Opus (YouTube's .webm) goes into .opus, AAC into .m4a.
  static String _originalExtension(String path) {
    final ext = p.extension(path).toLowerCase().replaceFirst('.', '');
    return switch (ext) {
      'webm' || 'opus' || 'ogg' => 'opus',
      'mp4' || 'm4a' || 'aac' => 'm4a',
      '' => 'm4a',
      _ => ext,
    };
  }

  static String _urlExtension(String url) {
    final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
    for (final ext in ['mp3', 'm4a', 'flac', 'ogg', 'opus', 'webm', 'aac']) {
      if (path.endsWith('.$ext')) return ext;
    }
    return 'mp3';
  }

  /// "Artist - Title", without characters Windows doesn't allow in names.
  @visibleForTesting
  static String fileNameFor(MusicTrack track, {double speed = 1.0}) =>
      _fileName(track, speed: speed);

  static String _fileName(MusicTrack track, {double speed = 1.0}) {
    final base = track.artist.trim().isEmpty
        ? track.title
        : '${track.artist} - ${track.title}';
    final suffix = (speed - 1.0).abs() < 0.005
        ? ''
        : ' (${speed.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '')}x)';
    final raw = '$base$suffix';
    var name = raw
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    // No trailing dots/spaces; keep well under the path length limit
    name = name.replaceAll(RegExp(r'[. ]+$'), '');
    if (name.length > 150) name = name.substring(0, 150).trim();
    return name.isEmpty ? 'song' : name;
  }

  /// [name].[ext] in [folder], or "name (2).ext" etc. if that's taken.
  static String _uniquePath(String folder, String name, String ext) {
    var path = p.join(folder, '$name.$ext');
    for (var i = 2; File(path).existsSync(); i++) {
      path = p.join(folder, '$name ($i).$ext');
    }
    return path;
  }

  void _set(String trackId, DownloadStage stage, {double? progress}) {
    final job = state.jobs[trackId];
    if (job == null) return;
    if (job.stage == stage && progress != null && job.progress != null) {
      // Only redraw for whole-percent changes
      if ((progress * 100).floor() == (job.progress! * 100).floor()) return;
    }
    _update(trackId, job.copyWith(stage: stage, progress: progress));
  }

  void _update(String trackId, DownloadJob job) {
    if (!mounted) return;
    state = state.copyWith(jobs: {...state.jobs, trackId: job});
  }

  /// Where new downloads are saved.
  void setFolder(String folder) {
    state = state.copyWith(folder: folder);
    _prefs?.setString(_prefFolder, folder);
  }

  /// Starts a failed download again, with the same format and folder.
  Future<void> retry(String trackId) async {
    final job = state.jobs[trackId];
    if (job == null || job.isActive) return;
    await download(
      job.track,
      format: job.format,
      folder: job.folder.isNotEmpty
          ? job.folder
          : (state.folder ?? defaultFolder() ?? ''),
      speed: job.speed,
      keepPitch: job.keepPitch,
    );
  }

  /// Takes a download off the list (the file stays where it is).
  void remove(String trackId) {
    final job = state.jobs[trackId];
    if (job == null || job.isActive) return;
    state = state.copyWith(jobs: {...state.jobs}..remove(trackId));
    _saveHistory();
  }

  /// Takes every finished or failed download off the list.
  void clearFinished() {
    state = state.copyWith(
      jobs: {
        for (final e in state.jobs.entries)
          if (e.value.isActive) e.key: e.value,
      },
    );
    _saveHistory();
  }

  void _saveHistory() {
    final done =
        state.jobs.values
            .where((j) => j.stage == DownloadStage.done && j.path != null)
            .toList()
          ..sort((a, b) => b.at.compareTo(a.at));
    _prefs?.setString(
      _prefHistory,
      jsonEncode([for (final j in done.take(300)) j.toJson()]),
    );
  }

  /// Opens a folder in Explorer.
  static Future<void> openFolder(String path) async {
    await Directory(path).create(recursive: true);
    await Process.run('explorer.exe', [path]);
  }

  /// Opens Explorer with the saved file selected.
  static Future<void> showInFolder(String path) async {
    await Process.run('explorer.exe', ['/select,', path]);
  }
}

class _DownloadError implements Exception {
  final String message;
  const _DownloadError(this.message);

  @override
  String toString() => message;
}

final downloadControllerProvider =
    StateNotifierProvider<DownloadController, DownloadState>(
      (ref) => DownloadController(ref),
    );
