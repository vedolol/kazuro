import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ascent_core/application/artist_credits.dart';
import 'package:ascent_core/application/audio_player_controller.dart';

/// Mirrors the player into Windows' System Media Transport Controls (SMTC):
/// the media flyout, lock screen, hardware media keys, and any app that reads
/// active media sessions via GlobalSystemMediaTransportControlsSessionManager
/// (ModernFlyouts, Rainmeter, wallpaper/widget apps, stream overlays, ...).
///
/// A Flutter desktop app has no SMTC session of its own; the Windows runner
/// creates one for the main window (`windows/runner/media_session.cpp`) and
/// forwards system button presses and seek requests back here.
class WindowsMediaSession {
  WindowsMediaSession(this._ref) {
    _channel.setMethodCallHandler(_onSystemCall);
    _ref.onDispose(() => _channel.setMethodCallHandler(null));
    _ref.listen<AudioPlayerState>(
      audioPlayerProvider,
      _sync,
      fireImmediately: true,
    );
    // All of a song's artists can arrive a moment after it starts.
    _ref.listen(
      artistCreditsProvider,
      (_, _) => _sync(null, _ref.read(audioPlayerProvider)),
    );
  }

  static const _channel = MethodChannel('ascent.music/media_session');

  /// The player reports its position many times a second; the flyout's seek
  /// bar doesn't need more than ~1 Hz, and every update is a channel call.
  static const _positionInterval = Duration(milliseconds: 900);

  final Ref _ref;

  /// What the system is currently showing, so only real changes are sent.
  String? _trackKey;
  bool _visible = false;
  bool _wasPlaying = false;
  bool _wasCanNext = false;
  bool _wasCanPrevious = false;
  double _sentSpeed = 1;
  Duration _sentPosition = Duration.zero;
  Duration _sentDuration = Duration.zero;
  DateTime? _sentAt;

  void _sync(AudioPlayerState? previous, AudioPlayerState state) {
    final track = state.currentTrack;
    if (track == null) {
      if (_visible) {
        _visible = false;
        _trackKey = null;
        _send('clear', null);
      }
      return;
    }

    _ref.read(artistCreditsProvider.notifier).request(track);
    final artist = artistNamesOf(track, _ref.read(artistCreditsProvider));
    final art = normalizeArtwork(track.artUrl);
    final key =
        '${track.id}\u0000${track.title}\u0000$artist\u0000${track.album}\u0000${art ?? ''}';
    final now = DateTime.now();
    final changed =
        key != _trackKey ||
        state.isPlaying != _wasPlaying ||
        state.hasNext != _wasCanNext ||
        state.hasPrevious != _wasCanPrevious ||
        (state.speed - _sentSpeed).abs() > 0.001 ||
        state.duration != _sentDuration ||
        // A seek (or restoring a saved position) jumps far compared with the
        // small steps normal playback reports.
        (state.position - _sentPosition).abs() > const Duration(seconds: 2);
    if (_visible &&
        !changed &&
        now.difference(_sentAt ?? now) < _positionInterval) {
      return;
    }

    _visible = true;
    _trackKey = key;
    _wasPlaying = state.isPlaying;
    _wasCanNext = state.hasNext;
    _wasCanPrevious = state.hasPrevious;
    _sentSpeed = state.speed;
    _sentPosition = state.position;
    _sentDuration = state.duration;
    _sentAt = now;
    _send('update', {
      'title': track.title,
      'artist': artist,
      'album': track.album,
      'art': art,
      'duration': state.duration.inMilliseconds,
      'position': state.position.inMilliseconds,
      'playing': state.isPlaying,
      'canNext': state.hasNext,
      'canPrevious': state.hasPrevious,
      'speed': state.speed,
    });
  }

  Future<void> _onSystemCall(MethodCall call) async {
    final player = _ref.read(audioPlayerProvider.notifier);
    try {
      switch (call.method) {
        case 'button':
          switch (call.arguments) {
            case 'play':
              await player.play();
            case 'pause':
            case 'stop':
              await player.pause();
            case 'next':
              await player.next();
            case 'previous':
              await player.previous();
            case 'fastForward':
              await _skip(player, const Duration(seconds: 10));
            case 'rewind':
              await _skip(player, const Duration(seconds: -10));
          }
        case 'seek':
          final milliseconds = call.arguments;
          if (milliseconds is int) {
            await player.seek(Duration(milliseconds: milliseconds));
          }
      }
    } catch (error) {
      debugPrint('[WindowsMediaSession] ${call.method} failed: $error');
    }
  }

  Future<void> _skip(AudioPlayerController player, Duration by) {
    final state = _ref.read(audioPlayerProvider);
    var target = state.position + by;
    if (target < Duration.zero) {
      target = Duration.zero;
    } else if (state.duration > Duration.zero && target > state.duration) {
      target = state.duration;
    }
    return player.seek(target);
  }

  /// Keeps http(s) URLs as-is and turns `file://` URIs into filesystem paths
  /// so the runner can pass local cover files to SMTC via a memory stream.
  @visibleForTesting
  static String? normalizeArtwork(String? artUrl) {
    if (artUrl == null) return null;
    final trimmed = artUrl.trim();
    if (trimmed.isEmpty) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri != null) {
      if (uri.scheme == 'http' || uri.scheme == 'https') return trimmed;
      if (uri.scheme == 'file') return uri.toFilePath();
    }
    return trimmed;
  }

  void _send(String method, Map<String, Object?>? arguments) {
    unawaited(_invoke(method, arguments));
  }

  Future<void> _invoke(String method, Map<String, Object?>? arguments) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on MissingPluginException {
      // Tests or runs without the Windows runner's native channel are fine.
    } catch (error) {
      debugPrint('[WindowsMediaSession] $method failed: $error');
    }
  }
}

final windowsMediaSessionProvider = Provider<WindowsMediaSession>(
  (ref) => WindowsMediaSession(ref),
);
