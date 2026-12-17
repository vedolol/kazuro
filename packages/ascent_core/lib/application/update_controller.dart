import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/constants/app_constants.dart';

/// A newer release than the running app.
@immutable
class AppUpdate {
  final String version;
  final String notes;
  final String url;

  const AppUpdate({
    required this.version,
    required this.notes,
    required this.url,
  });
}

@immutable
class UpdateState {
  final AppUpdate? available;

  /// 0..1 while the new version downloads, null otherwise.
  final double? progress;
  final bool installing;
  final String? error;

  /// The new version is downloaded (on Android, Install opens the system
  /// installer again without downloading it again).
  final bool downloaded;

  const UpdateState({
    this.available,
    this.progress,
    this.installing = false,
    this.error,
    this.downloaded = false,
  });

  bool get busy => progress != null || installing;

  UpdateState copyWith({
    AppUpdate? available,
    double? progress,
    bool clearProgress = false,
    bool? installing,
    String? error,
    bool clearError = false,
    bool? downloaded,
  }) {
    return UpdateState(
      available: available ?? this.available,
      progress: clearProgress ? null : (progress ?? this.progress),
      installing: installing ?? this.installing,
      error: clearError ? null : (error ?? this.error),
      downloaded: downloaded ?? this.downloaded,
    );
  }
}

/// Checks the link worker for a newer release (see link-worker/src/updates.js)
/// and installs it: the setup exe on Windows (it upgrades in place and starts
/// the app again), the APK on Android (the system asks to install it).
/// Updates are required: the app stays covered until it's updated (see
/// UpdateGate).
class UpdateController extends StateNotifier<UpdateState> {
  static const _channel = MethodChannel('ascent/update');

  /// How often a running app looks for a new release.
  static const checkEvery = Duration(minutes: 10);

  final Dio _dio;
  Timer? _timer;
  AppLifecycleListener? _lifecycle;
  DateTime? _lastCheck;

  /// The new version's file once it's downloaded.
  ({String version, String path})? _file;

  /// Runs before the Windows installer closes the app (saves the session so
  /// the new version carries on where this one was).
  Future<void> Function()? beforeInstall;

  UpdateController({Dio? dio, bool autoCheck = true})
    : _dio = dio ?? Dio(),
      super(const UpdateState()) {
    // Builds without a version (flutter run, tests) never update themselves
    if (!autoCheck || AppConstants.appVersion.isEmpty) return;
    // Right after launch (leaving the first frames alone), then regularly
    // while the app runs, and whenever it comes back to the front
    _timer = Timer(const Duration(seconds: 2), () {
      check();
      _timer = Timer.periodic(checkEvery, (_) => check());
    });
    _lifecycle = AppLifecycleListener(
      onResume: () {
        final last = _lastCheck;
        if (last == null ||
            DateTime.now().difference(last) > const Duration(minutes: 1)) {
          check();
        }
      },
    );
  }

  /// Whether release [a] is newer than [b] (versions like "2026.10.23-2").
  static bool isNewer(String a, String b) {
    List<int> parts(String v) => [
      for (final s in v.replaceFirst('v', '').split(RegExp(r'[.\-+]')))
        int.tryParse(s) ?? 0,
    ];
    final x = parts(a), y = parts(b);
    for (var i = 0; i < x.length || i < y.length; i++) {
      final d = (i < x.length ? x[i] : 0) - (i < y.length ? y[i] : 0);
      if (d != 0) return d > 0;
    }
    return false;
  }

  Future<AppUpdate?> check() async {
    _lastCheck = DateTime.now();
    try {
      final res = await _dio.get<Map<String, dynamic>>(
        '${AppConstants.syncBaseUrl}/update/latest',
        options: Options(receiveTimeout: const Duration(seconds: 15)),
      );
      final data = res.data ?? const {};
      final version = data['version'] as String? ?? '';
      final url = data[Platform.isAndroid ? 'android' : 'windows'] as String?;
      if (url == null || !isNewer(version, AppConstants.appVersion)) {
        return null;
      }
      final update = AppUpdate(
        version: version,
        notes: (data['notes'] as String? ?? '').trim(),
        url: url,
      );
      // An even newer release while one downloads waits until that's done
      if (mounted && !state.busy && state.available?.version != version) {
        state = UpdateState(available: update);
      }
      return update;
    } catch (e) {
      debugPrint('[UpdateController] Check failed: $e');
      return null;
    }
  }

  /// Downloads the new version (once) and starts installing it.
  Future<void> install() async {
    final update = state.available;
    if (update == null || state.busy) return;
    try {
      var file = _file?.version == update.version ? _file!.path : null;
      if (file == null || !File(file).existsSync()) {
        state = state.copyWith(progress: 0, clearError: true);
        final dir = Directory(
          p.join((await getTemporaryDirectory()).path, 'updates'),
        );
        if (dir.existsSync()) dir.deleteSync(recursive: true);
        dir.createSync(recursive: true);
        file = p.join(
          dir.path,
          Platform.isAndroid ? 'ascent.music.apk' : 'ascent.music-setup.exe',
        );
        await _dio.download(
          update.url,
          file,
          onReceiveProgress: (got, total) {
            if (total > 0 && mounted) {
              state = state.copyWith(progress: got / total);
            }
          },
        );
        _file = (version: update.version, path: file);
      }
      state = state.copyWith(
        clearProgress: true,
        clearError: true,
        installing: true,
        downloaded: true,
      );
      if (Platform.isAndroid) {
        final started = await _channel.invokeMethod<String>('installApk', {
          'path': file,
        });
        // The system installer takes over; if the user backs out of it the
        // update screen offers the install again
        state = state.copyWith(
          installing: false,
          error: started == 'permission'
              ? 'Allow installs from Kazuro, then tap Install again'
              : null,
        );
      } else {
        await beforeInstall?.call();
        // Silent upgrade in place; the installer closes this copy and starts
        // the new one (installer/ascent_music.iss)
        await Process.start(file, [
          '/SILENT',
          '/SP-',
          '/NOCANCEL',
          '/CLOSEAPPLICATIONS',
        ], mode: ProcessStartMode.detached);
      }
    } catch (e) {
      debugPrint('[UpdateController] Install failed: $e');
      if (mounted) {
        state = state.copyWith(
          clearProgress: true,
          installing: false,
          error: "Couldn't download the update",
        );
      }
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle?.dispose();
    super.dispose();
  }
}

final updateControllerProvider =
    StateNotifierProvider<UpdateController, UpdateState>(
      (ref) => UpdateController(),
    );
