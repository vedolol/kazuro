import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/platform/device_info.dart';
import '../core/theme/dynamic_theme_provider.dart';
import '../data/datasources/audio_analysis_service.dart';
import '../data/datasources/ffmpeg_service.dart';
import '../data/datasources/youtube_audio_service.dart';
import '../data/repositories/unified_music_repository.dart';
import '../domain/models/music_track.dart';
import 'library_controller.dart';
import 'listening_stats.dart';
import 'lyrics_controller.dart';
import 'offline_manager.dart';
import 'recommendations.dart';
import 'sync_controller.dart';

enum PlaybackRepeatMode { off, all, one }

enum AudioEqualizerPreset { flat, bass, vocal, rock, electronic, custom }

/// Centre frequencies (Hz) of the equalizer's bands, one octave apart.
const equalizerBands = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000];

/// How far each band can be raised or lowered, in dB.
const equalizerRange = 12.0;

extension AudioEqualizerPresetInfo on AudioEqualizerPreset {
  String get label => switch (this) {
    AudioEqualizerPreset.flat => 'Flat',
    AudioEqualizerPreset.bass => 'Bass',
    AudioEqualizerPreset.vocal => 'Vocal',
    AudioEqualizerPreset.rock => 'Rock',
    AudioEqualizerPreset.electronic => 'Electronic',
    AudioEqualizerPreset.custom => 'Custom',
  };

  /// Gain per band of [equalizerBands] (custom has none of its own).
  List<double> get gains => switch (this) {
    AudioEqualizerPreset.flat ||
    AudioEqualizerPreset.custom => const [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    AudioEqualizerPreset.bass => const [6, 6, 4, 2, 0, 0, 0, 0, -1, -1],
    AudioEqualizerPreset.vocal => const [-2, -2, -1, 0, 2, 4, 5, 4, 2, 1],
    AudioEqualizerPreset.rock => const [4, 3, 2, 0, -1, -1, 1, 2, 3, 4],
    AudioEqualizerPreset.electronic => const [5, 4, 3, 0, -1, 1, 0, 2, 3, 3],
  };
}

@immutable
class AudioPlayerState {
  final MusicTrack? currentTrack;
  final bool isPlaying;
  final bool isBuffering;
  final Duration position;
  final Duration duration;
  final Duration buffered;
  final double volume; // 0.0 to 1.0
  final double speed;

  /// Keep the voice/instruments at their original pitch when changing speed.
  /// Turn it off to get the natural "slowed record" effect instead.
  final bool preservePitch;
  final bool isShuffle;
  final PlaybackRepeatMode repeatMode;
  final List<MusicTrack> queue;
  final int currentIndex;

  /// Songs started recently, newest first. Used by the queue's History view.
  final List<MusicTrack> history;

  /// Where the queue came from: `playlist:<id>`, 'liked', or null.
  final String? source;

  /// Keep playing recommended songs when a playlist (or Liked songs) ends.
  final bool autoplay;

  /// A short fade between songs. Zero disables it.
  final int crossfadeSeconds;

  /// Audio shaping. These apply on the device that is actually playing.
  final bool normalizeVolume;
  final double bassBoost;
  final AudioEqualizerPreset equalizer;

  /// The gain of each equalizer band (see [equalizerBands]).
  final List<double> equalizerGains;
  final bool gapless;

  /// Skip the silence at the end of songs (moves on as soon as a song's
  /// last few seconds go quiet).
  final bool trimSilence;

  /// When the sleep timer pauses playback, or null when it's off.
  final DateTime? sleepAt;

  /// The sleep timer pauses when the current song ends.
  final bool sleepAfterTrack;

  /// The other device this one is controlling (it plays the music), or null
  /// when playing here.
  final String? remoteDeviceId;
  final String? remoteDeviceName;

  /// Short message about the current track, e.g. when only a preview plays.
  final String? notice;

  const AudioPlayerState({
    this.currentTrack,
    this.isPlaying = false,
    this.isBuffering = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.buffered = Duration.zero,
    this.volume = 0.3,
    this.speed = 1.0,
    this.preservePitch = false,
    this.isShuffle = false,
    this.repeatMode = PlaybackRepeatMode.off,
    this.queue = const [],
    this.currentIndex = -1,
    this.history = const [],
    this.source,
    this.autoplay = true,
    this.crossfadeSeconds = 0,
    this.normalizeVolume = false,
    this.bassBoost = 0,
    this.equalizer = AudioEqualizerPreset.flat,
    this.equalizerGains = const [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    this.gapless = false,
    this.trimSilence = false,
    this.sleepAt,
    this.sleepAfterTrack = false,
    this.remoteDeviceId,
    this.remoteDeviceName,
    this.notice,
  });

  bool get hasTrack => currentTrack != null;
  bool get isRemote => remoteDeviceId != null;
  bool get sleepTimerOn => sleepAt != null || sleepAfterTrack;
  bool get isRadio => source?.startsWith('radio:') ?? false;

  /// Whether [source] (`playlist:<id>`, 'liked') is what's playing.
  bool isPlayingFrom(String source) => this.source == source && hasTrack;

  bool get hasNext =>
      isShuffle ||
      (currentIndex >= 0 && currentIndex < queue.length - 1) ||
      repeatMode == PlaybackRepeatMode.all ||
      (autoplay && source != null) ||
      isRadio;
  bool get hasPrevious => (currentIndex > 0) || position.inSeconds > 3;

  double get progress {
    if (duration.inMilliseconds <= 0) return 0.0;
    return (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
  }

  double get bufferedProgress {
    if (duration.inMilliseconds <= 0) return 0.0;
    return (buffered.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);
  }

  AudioPlayerState copyWith({
    MusicTrack? currentTrack,
    bool clearCurrentTrack = false,
    bool? isPlaying,
    bool? isBuffering,
    Duration? position,
    Duration? duration,
    Duration? buffered,
    double? volume,
    double? speed,
    bool? preservePitch,
    bool? isShuffle,
    PlaybackRepeatMode? repeatMode,
    List<MusicTrack>? queue,
    int? currentIndex,
    List<MusicTrack>? history,
    String? source,
    bool clearSource = false,
    bool? autoplay,
    int? crossfadeSeconds,
    bool? normalizeVolume,
    double? bassBoost,
    AudioEqualizerPreset? equalizer,
    List<double>? equalizerGains,
    bool? gapless,
    bool? trimSilence,
    DateTime? sleepAt,
    bool? sleepAfterTrack,
    bool clearSleep = false,
    String? remoteDeviceId,
    String? remoteDeviceName,
    bool clearRemote = false,
    String? notice,
    bool clearNotice = false,
  }) {
    return AudioPlayerState(
      currentTrack: clearCurrentTrack
          ? null
          : (currentTrack ?? this.currentTrack),
      isPlaying: isPlaying ?? this.isPlaying,
      isBuffering: isBuffering ?? this.isBuffering,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      buffered: buffered ?? this.buffered,
      volume: volume ?? this.volume,
      speed: speed ?? this.speed,
      preservePitch: preservePitch ?? this.preservePitch,
      isShuffle: isShuffle ?? this.isShuffle,
      repeatMode: repeatMode ?? this.repeatMode,
      queue: queue ?? this.queue,
      currentIndex: currentIndex ?? this.currentIndex,
      history: history ?? this.history,
      source: clearSource ? null : (source ?? this.source),
      autoplay: autoplay ?? this.autoplay,
      crossfadeSeconds: crossfadeSeconds ?? this.crossfadeSeconds,
      normalizeVolume: normalizeVolume ?? this.normalizeVolume,
      bassBoost: bassBoost ?? this.bassBoost,
      equalizer: equalizer ?? this.equalizer,
      equalizerGains: equalizerGains ?? this.equalizerGains,
      gapless: gapless ?? this.gapless,
      trimSilence: trimSilence ?? this.trimSilence,
      sleepAt: clearSleep ? null : (sleepAt ?? this.sleepAt),
      sleepAfterTrack: clearSleep
          ? false
          : (sleepAfterTrack ?? this.sleepAfterTrack),
      remoteDeviceId: clearRemote
          ? null
          : (remoteDeviceId ?? this.remoteDeviceId),
      remoteDeviceName: clearRemote
          ? null
          : (remoteDeviceName ?? this.remoteDeviceName),
      notice: clearNotice ? null : (notice ?? this.notice),
    );
  }
}

class AudioPlayerController extends StateNotifier<AudioPlayerState> {
  final Ref _ref;
  late final Player _player;
  final List<StreamSubscription> _subscriptions = [];
  int _playRequest = 0;
  final _random = math.Random();

  /// True while a stream is being looked up, before mpv has anything to play.
  bool _resolving = false;

  /// Lookups in flight or done recently, so hovering a song before clicking
  /// it makes playback start almost instantly.
  final Map<String, ({Future<MusicTrack?> result, DateTime at})> _resolved = {};
  int _prefetchesInFlight = 0;

  /// The resolved URL currently loaded in mpv, so changing the pitch mode can
  /// reopen it and rebuild mpv's automatic speed filter.
  MusicTrack? _currentPlayable;
  bool _reloadingForPitch = false;

  static const _prefVolume = 'ascent_volume';
  static const _prefAutoplay = 'ascent_autoplay';
  static const _prefCrossfade = 'ascent_crossfade_seconds';
  static const _prefNormalize = 'ascent_normalize_volume';
  static const _prefBass = 'ascent_bass_boost';
  static const _prefEqualizer = 'ascent_equalizer';
  static const _prefGapless = 'ascent_gapless';
  static const _prefEqualizerGains = 'ascent_equalizer_gains';
  static const _prefTrimSilence = 'ascent_trim_silence';
  static const _prefSpeed = 'ascent_playback_speed';
  static const _prefPreservePitch = 'ascent_preserve_pitch';
  static const _prefSession = 'ascent_last_session';
  static const _prefStreamCache = 'ascent_stream_cache';
  SharedPreferences? _prefs;
  Timer? _saveTimer;
  bool _crossfading = false;
  int _fadeGeneration = 0;
  Duration _lastStatsPosition = Duration.zero;

  /// The queue before the last destructive edit, for Undo.
  ({List<MusicTrack> queue, int index})? _queueUndo;

  /// Where to start the restored last song once play is pressed (it isn't
  /// loaded into the player until then).
  Duration? _pendingRestore;

  /// The play request that is already a retry with a freshly looked-up
  /// stream (see [_onStartFailure]); failing again shows an error.
  int _retriedRequest = -1;
  Timer? _errorCheck;

  /// Sends commands to the device being controlled (see [attachRemote]).
  void Function(Map<String, Object?> command)? _remoteSend;
  Timer? _remoteTicker;
  Duration _remoteBase = Duration.zero;
  DateTime _remoteBaseAt = DateTime.now();

  /// When [state.position] was last updated from the player (or set by a
  /// seek). The player reports position in steps; this lets the listen along
  /// project it forward instead of aiming a step behind.
  DateTime _positionUpdatedAt = DateTime.now();

  /// While this device follows someone else's listen along (see
  /// ListenAlongController), playback controls stay local and transport
  /// changes are left to the host.
  bool _listenGuest = false;
  VoidCallback? _listenToggle;
  VoidCallback? _listenPause;
  VoidCallback? _listenPlay;
  VoidCallback? _listenLeft;

  AudioPlayerController(this._ref) : super(const AudioPlayerState()) {
    _initPlayer();
    _restore();
  }

  void _initPlayer() {
    _player = Player(
      configuration: const PlayerConfiguration(title: 'Kazuro'),
    );

    // Initial volume
    _player.setVolume(_mpvVolume(state.volume));

    // Wire player streams
    _subscriptions.add(
      _player.stream.playing.listen((playing) {
        if (_remoteSend != null) return;
        // Playback (re)starts from the current position; project from here
        // until the next position update arrives.
        if (playing) _positionUpdatedAt = DateTime.now();
        state = state.copyWith(isPlaying: playing);
        if (!playing) _lastStatsPosition = state.position;
        _scheduleSave(immediately: !playing);
      }),
    );

    _subscriptions.add(
      _player.stream.buffering.listen((buffering) {
        if (_remoteSend != null) return;
        state = state.copyWith(isBuffering: buffering || _resolving);
      }),
    );

    _subscriptions.add(
      _player.stream.position.listen((pos) {
        if (_remoteSend != null) return;
        _positionUpdatedAt = DateTime.now();
        // The spinner is turned on while a stream is looked up; if mpv then
        // starts without reporting any buffering, nothing would turn it off
        // (and lyrics, which pause their animation while buffering, would
        // just jump from update to update)
        final stuckBuffering =
            state.isBuffering &&
            !_resolving &&
            _player.state.playing &&
            pos > state.position;
        state = state.copyWith(
          position: pos,
          isBuffering: stuckBuffering ? false : null,
        );
        _recordListeningProgress(pos);
        _scheduleSave();
        _maybeStartCrossfade(pos);
        _maybeStartGapless(pos);
        _maybeSkipSilence(pos);
        _maybeRefreshUpcoming(pos);
      }),
    );

    // Why a lookup is slow or failing (YouTube blocking, yt-dlp updating)
    _subscriptions.add(
      YoutubeAudioService.statusMessages.listen((message) {
        if (_resolving && _remoteSend == null) {
          state = state.copyWith(notice: message);
        }
      }),
    );

    _subscriptions.add(
      _player.stream.error.listen((error) {
        if (_remoteSend != null) return;
        debugPrint('[AudioPlayerController] Playback error: $error');
        // mpv also reports errors it recovers from, so unless the stream
        // couldn't be opened at all, give it a moment before judging
        final request = _playRequest;
        final fatal = error.startsWith('Failed to open');
        _errorCheck?.cancel();
        _errorCheck = Timer(
          fatal ? Duration.zero : const Duration(seconds: 3),
          () => _onStartFailure(request, fatal: fatal),
        );
      }),
    );

    _subscriptions.add(
      _player.stream.duration.listen((dur) {
        if (_remoteSend == null && dur > Duration.zero) {
          state = state.copyWith(duration: dur);
        }
      }),
    );

    _subscriptions.add(
      _player.stream.buffer.listen((buf) {
        if (_remoteSend != null) return;
        state = state.copyWith(buffered: buf);
      }),
    );

    _subscriptions.add(
      _player.stream.completed.listen((completed) {
        if (completed && _remoteSend == null && !_reloadingForPitch) {
          _onTrackCompleted();
        }
      }),
    );
  }

  /// Plays [track]. With [newQueue] the queue is replaced, and [source] says
  /// where it came from (`playlist:<id>`, 'liked'; null for anything else).
  Future<void> playTrack(
    MusicTrack track, {
    List<MusicTrack>? newQueue,
    Duration startAt = Duration.zero,
    String? source,
    bool fromCrossfade = false,
    bool isRetry = false,
    bool autoPlay = true,
    bool fromListenAlong = false,
  }) async {
    // Picking a song while listening along leaves the session and plays it
    // here instead.
    if (_listenGuest && !fromListenAlong) {
      _listenLeft?.call();
      endListenGuest();
    }
    if (!fromCrossfade) _cancelCrossfade();
    final queue =
        newQueue ??
        (state.queue.contains(track) ? state.queue : [...state.queue, track]);
    final index = queue.indexOf(track);
    if (_remoteSend != null) {
      _remoteSend!({
        'action': 'playTrack',
        'track': track.toJson(),
        if (newQueue != null)
          'queue': [for (final t in _queueWindow(newQueue, index)) t.toJson()],
        if (newQueue != null) 'source': source,
        if (startAt > Duration.zero) 'positionMs': startAt.inMilliseconds,
      });
      state = state.copyWith(
        currentTrack: track,
        queue: queue,
        currentIndex: index >= 0 ? index : 0,
        position: startAt,
        duration: track.duration,
        isBuffering: true,
        source: source,
        clearSource: newQueue != null && source == null,
      );
      return;
    }
    final request = ++_playRequest;
    if (newQueue != null) _shufflePlayed.clear();
    _shufflePlayed.add(track.id);
    _pendingRestore = null;
    _errorCheck?.cancel();
    final offlineTrack = _localCopy(track);
    _currentPlayable = null;
    _trailingSilence = null;
    if (_loudnessGainDb != 0) {
      _loudnessGainDb = 0;
      _applyGain();
    }

    final history = [
      track,
      for (final old in state.history)
        if (old.id != track.id) old,
    ].take(60).toList();
    state = state.copyWith(
      currentTrack: track,
      queue: queue,
      currentIndex: index >= 0 ? index : 0,
      history: history,
      source: source,
      clearSource: newQueue != null && source == null,
      position: startAt,
      duration: track.duration,
      buffered: Duration.zero,
      isPlaying: false,
      isBuffering: true,
      clearNotice: true,
    );
    _positionUpdatedAt = DateTime.now();
    _scheduleSave(immediately: true);

    // Everything except local files and direct Audius streams needs resolving
    // (YouTube stream URLs expire; Deezer/iTunes tracks are 30s previews).
    final needsResolve =
        offlineTrack == null &&
        track.source != TrackSource.localFile &&
        !(track.source == TrackSource.audiusFull &&
            track.streamUrl.startsWith('http'));
    // Set before stop() so its "not buffering" event doesn't hide the spinner
    _resolving = needsResolve;

    _ref.read(dynamicThemeProvider.notifier).updateFromTrack(track);
    if (!isRetry) {
      _ref.read(libraryControllerProvider.notifier).addRecentlyPlayed(track);
      _ref.read(listeningStatsProvider.notifier).recordPlay(track);
    }
    _lastStatsPosition = startAt;
    await _player.stop();
    await _applyPitchCorrection();

    var playable = offlineTrack ?? track;
    var isPreview = false;
    if (needsResolve) {
      MusicTrack? resolved = _savedStream(track);
      try {
        resolved ??= await _resolve(track)
            .timeout(const Duration(seconds: 40), onTimeout: () => null);
      } catch (e) {
        debugPrint('[AudioPlayerController] Stream resolution error: $e');
      }
      if (request != _playRequest) return;
      _resolving = false;

      if (resolved != null) {
        playable = resolved;
      } else if (!track.streamUrl.startsWith('http') ||
          track.source == TrackSource.streamFull) {
        debugPrint(
          '[AudioPlayerController] Could not resolve a stream for ${track.title}',
        );
        state = state.copyWith(
          isBuffering: false,
          isPlaying: false,
          notice: "This song isn't available right now",
        );
        return;
      }
      isPreview =
          (playable.source == TrackSource.deezerPreview ||
              playable.source == TrackSource.itunesPreview) &&
          YoutubeAudioService.youtubeVideoIdOf(playable) == null;
      if (isPreview) {
        state = state.copyWith(
          notice: 'Full song unavailable · playing a 30-second preview',
        );
      }
      if (playable.duration > Duration.zero) {
        state = state.copyWith(duration: playable.duration);
      }
      if (!isPreview) {
        // Remember the real length and exact recording (used for links)
        state = state.copyWith(
          currentTrack: track.copyWith(
            duration: playable.duration,
            extraMetadata: playable.extraMetadata,
          ),
        );
        _saveStream(track.id, playable);
      }
    }

    // Previews start mid-song, so synced lyrics would be out of step
    if (isPreview) {
      _ref.read(lyricsControllerProvider.notifier).clear();
    } else {
      _ref.read(lyricsControllerProvider.notifier).loadLyricsForTrack(playable);
    }

    _currentPlayable = playable;
    try {
      if (startAt > Duration.zero || !autoPlay) {
        // Resume where the song was left, or load it paused (listen along):
        // open paused, seek once the length is known, then play if needed
        await _player.open(Media(playable.streamUrl), play: false);
        if (startAt > Duration.zero) {
          await _player.stream.duration
              .firstWhere((d) => d > Duration.zero)
              .timeout(
                const Duration(seconds: 10),
                onTimeout: () => Duration.zero,
              );
          if (request != _playRequest) return;
          await _player.seek(startAt);
        }
        if (autoPlay) await _player.play();
      } else {
        await _player.open(Media(playable.streamUrl), play: true);
      }
      await _applyPitchCorrection();
      await _player.setRate(state.speed);
      if (request == _playRequest) {
        _prefetchUpcoming();
        unawaited(_topUpRadio());
        unawaited(_analyzeCurrent(request, playable));
      }
    } catch (e) {
      _resolved.remove(track.id);
      debugPrint(
        '[AudioPlayerController] Error playing track ${playable.title}: $e',
      );
      if (request == _playRequest) {
        state = state.copyWith(isBuffering: false, isPlaying: false);
      }
    }
  }

  /// The player reported an error for play request [request]. If the song
  /// never got going, the stream link was bad (expired, or one YouTube
  /// refuses to serve): look up a fresh one and try once more before telling
  /// the user it can't be played.
  void _onStartFailure(int request, {required bool fatal}) {
    final track = state.currentTrack;
    if (request != _playRequest || track == null || _remoteSend != null) {
      return;
    }
    final player = _player.state;
    if (player.duration > Duration.zero &&
        (player.playing || player.position > Duration.zero)) {
      return; // it recovered
    }
    if (!fatal && (_resolving || player.buffering)) {
      // Still loading; look again in a moment
      _errorCheck = Timer(
        const Duration(seconds: 3),
        () => _onStartFailure(request, fatal: false),
      );
      return;
    }
    if (_retriedRequest != request) {
      debugPrint(
        '[AudioPlayerController] Retrying ${track.title} with a fresh stream',
      );
      _forgetStream(track.id);
      _ref.read(musicRepositoryProvider).forgetStream(track);
      playTrack(
        track,
        newQueue: state.queue,
        source: state.source,
        startAt: state.position,
        isRetry: true,
      );
      _retriedRequest = _playRequest;
      return;
    }
    state = state.copyWith(
      isPlaying: false,
      isBuffering: false,
      notice: "Couldn't play this song",
    );
  }

  Future<MusicTrack?> _resolve(MusicTrack track) {
    final cached = _resolved[track.id];
    // Stream URLs stay valid for hours; refresh well before that
    if (cached != null &&
        DateTime.now().difference(cached.at) < const Duration(minutes: 90)) {
      return cached.result;
    }
    final result = _ref
        .read(musicRepositoryProvider)
        .findFullStreamForTrack(track);
    _resolved[track.id] = (result: result, at: DateTime.now());
    result.then(
      (r) {
        if (r == null) {
          _resolved.remove(track.id);
        } else if (YoutubeAudioService.youtubeVideoIdOf(r) != null) {
          _saveStream(track.id, r);
        }
      },
      onError: (_) {
        _resolved.remove(track.id);
      },
    );
    return result;
  }

  /// A copy of [track] on this device (saved for offline on the phone, or
  /// downloaded on the PC), played instead of streaming it.
  MusicTrack? _localCopy(MusicTrack track) =>
      _ref.read(offlineManagerProvider.notifier).localTrackFor(track) ??
      _ref.read(downloadedCopyProvider)(track);

  /// Starts looking up [track]'s stream ahead of a likely click.
  void prefetch(MusicTrack track) {
    if (_localCopy(track) != null) return;
    if (track.source == TrackSource.localFile ||
        _resolved.containsKey(track.id))
      return;
    if (_savedStream(track) != null) return;
    if (track.source == TrackSource.audiusFull &&
        track.streamUrl.startsWith('http'))
      return;
    if (_prefetchesInFlight >= 3) return;
    _prefetchesInFlight++;
    _resolve(track).whenComplete(() => _prefetchesInFlight--).ignore();
  }

  // ---------------------------------------------------------------------------
  // Restoring the last session, saved stream links, preloading

  Future<void> _restore() async {
    final prefs = _prefs = await SharedPreferences.getInstance();

    // Android: the player stays at full volume and the phone's volume buttons
    // control loudness. Windows: 30% unless the user changed it.
    final volume = Platform.isAndroid
        ? 1.0
        : (prefs.getDouble(_prefVolume) ?? 0.3);
    state = state.copyWith(
      volume: volume,
      speed: (prefs.getDouble(_prefSpeed) ?? 1.0).clamp(0.5, 2.0),
      preservePitch: prefs.getBool(_prefPreservePitch) ?? false,
      autoplay: prefs.getBool(_prefAutoplay) ?? true,
      crossfadeSeconds: prefs.getInt(_prefCrossfade) ?? 0,
      normalizeVolume: prefs.getBool(_prefNormalize) ?? false,
      bassBoost: prefs.getDouble(_prefBass) ?? 0,
      equalizer:
          AudioEqualizerPreset.values.asNameMap()[prefs.getString(
            _prefEqualizer,
          )] ??
          AudioEqualizerPreset.flat,
      gapless: prefs.getBool(_prefGapless) ?? false,
      trimSilence: prefs.getBool(_prefTrimSilence) ?? false,
    );
    final preset = state.equalizer;
    if (state.bassBoost > 0) _lastBassBoost = state.bassBoost;
    List<double>? savedGains;
    try {
      final raw = jsonDecode(prefs.getString(_prefEqualizerGains) ?? 'null');
      if (raw is List && raw.length == equalizerBands.length) {
        savedGains = [for (final g in raw) (g as num).toDouble()];
      }
    } catch (_) {}
    state = state.copyWith(
      equalizerGains: preset == AudioEqualizerPreset.custom
          ? (savedGains ?? preset.gains)
          : preset.gains,
    );
    await _player.setVolume(_mpvVolume(volume));
    await _applyPitchCorrection();
    await _player.setRate(state.speed);
    await _applyAudioFilters();
    unawaited(_startSync());

    final raw = prefs.getString(_prefSession);
    if (raw == null || state.currentTrack != null || _remoteSend != null)
      return;
    try {
      final session = jsonDecode(raw) as Map<String, dynamic>;
      final track = MusicTrack.fromJson(
        Map<String, dynamic>.from(session['track'] as Map),
      );
      final queue = [
        for (final t in (session['queue'] as List? ?? const []))
          MusicTrack.fromJson(Map<String, dynamic>.from(t as Map)),
      ];
      final position = Duration(
        milliseconds: (session['positionMs'] as int?) ?? 0,
      );
      final history = [
        for (final t in (session['history'] as List? ?? const []))
          MusicTrack.fromJson(Map<String, dynamic>.from(t as Map)),
      ];
      final index = queue.indexWhere((t) => t.id == track.id);
      _pendingRestore = position;
      state = state.copyWith(
        currentTrack: track,
        queue: index >= 0 ? queue : [track],
        currentIndex: index >= 0 ? index : 0,
        history: history,
        position: position,
        duration: track.duration,
        isPlaying: false,
        source: session['source'] as String?,
      );
      _ref.read(dynamicThemeProvider.notifier).updateFromTrack(track);
      _ref.read(lyricsControllerProvider.notifier).loadLyricsForTrack(track);
      if (session['resume'] == true) {
        // The app restarted itself mid-song (see [saveForRestart]); carry on.
        // Saving again drops the flag, so a later normal launch stays paused.
        _saveSession();
        unawaited(play());
        return;
      }
      // Have its stream ready, so pressing play starts quickly
      if (_savedStream(track) == null) prefetch(track);
    } catch (e) {
      debugPrint('[AudioPlayerController] Could not restore the last song: $e');
    }
  }

  /// Saves the current song, position and queue, at most every few seconds
  /// (right away on pause and song changes).
  void _scheduleSave({bool immediately = false}) {
    // The device being controlled keeps its own session; a guest shouldn't
    // replace its library session with the host's songs either
    if (_prefs == null || _remoteSend != null || _listenGuest) return;
    _sessionChanged(soon: immediately);
    if (immediately) {
      _saveTimer?.cancel();
      _saveTimer = null;
      _saveSession();
    } else {
      _saveTimer ??= Timer(const Duration(seconds: 5), () {
        _saveTimer = null;
        _saveSession();
      });
    }
  }

  Future<void> _saveSession({bool resume = false}) async {
    if (_listenGuest) return;
    final track = state.currentTrack;
    if (track == null || _prefs == null) return;
    if (_syncStarted) {
      unawaited(
        _prefs!.setInt(_prefSessionAt, _sessionAt.millisecondsSinceEpoch),
      );
    }
    // A long queue around the current song is plenty
    final start = math.max(0, state.currentIndex - 50);
    final queue = state.queue.skip(start).take(200).toList();
    await _prefs!.setString(
      _prefSession,
      jsonEncode({
        'track': track.toJson(),
        'positionMs': (_pendingRestore ?? state.position).inMilliseconds,
        'queue': [for (final t in queue) t.toJson()],
        'history': [for (final t in state.history.take(60)) t.toJson()],
        if (state.source != null) 'source': state.source,
        if (resume) 'resume': true,
      }),
    );
  }

  /// Saves the session for a restart of the app (after a graphics driver
  /// reset), so the next launch keeps playing where this one is.
  Future<void> saveForRestart() async {
    if (_remoteSend != null) return;
    _saveTimer?.cancel();
    _saveTimer = null;
    await _saveSession(resume: state.isPlaying || _resolving);
  }

  /// When a YouTube stream link expires (it's written in the link itself).
  static DateTime? _linkExpiry(String url) {
    final expire = int.tryParse(
      Uri.tryParse(url)?.queryParameters['expire'] ?? '',
    );
    return expire == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(expire * 1000);
  }

  Map<String, dynamic> _streamCache() {
    try {
      return Map<String, dynamic>.from(
        jsonDecode(_prefs?.getString(_prefStreamCache) ?? '{}') as Map,
      );
    } catch (_) {
      return {};
    }
  }

  /// A stream link looked up earlier (also in a previous run) that is still
  /// valid for a while, or null.
  MusicTrack? _savedStream(MusicTrack track) {
    final entry = _streamCache()[track.id];
    if (entry is! Map) return null;
    try {
      final saved = MusicTrack.fromJson(Map<String, dynamic>.from(entry));
      final expiry = _linkExpiry(saved.streamUrl);
      if (expiry == null ||
          expiry.difference(DateTime.now()) < const Duration(minutes: 20))
        return null;
      return saved;
    } catch (_) {
      return null;
    }
  }

  @visibleForTesting
  MusicTrack? debugSavedStream(MusicTrack track) => _savedStream(track);

  void _saveStream(String trackId, MusicTrack playable) {
    if (_prefs == null || _linkExpiry(playable.streamUrl) == null) return;
    final cache = _streamCache();
    // Drop expired links and keep the newest 150
    cache.removeWhere((_, v) {
      final url = v is Map ? v['streamUrl'] as String? : null;
      final expiry = url == null ? null : _linkExpiry(url);
      return expiry == null || expiry.isBefore(DateTime.now());
    });
    cache.remove(trackId);
    cache[trackId] = playable.toJson();
    while (cache.length > 150) {
      cache.remove(cache.keys.first);
    }
    _prefs!.setString(_prefStreamCache, jsonEncode(cache));
  }

  void _forgetStream(String trackId) {
    _resolved.remove(trackId);
    final cache = _streamCache();
    if (cache.remove(trackId) != null)
      _prefs?.setString(_prefStreamCache, jsonEncode(cache));
  }

  /// The song shuffle plays next, picked ahead of time so its stream can be
  /// looked up while this one plays.
  MusicTrack? _shufflePick;

  /// Songs already played in this shuffle round, so none repeats until every
  /// song has had a turn.
  final Set<String> _shufflePlayed = {};

  MusicTrack? _shuffleNext() {
    final queue = state.queue;
    final current = state.currentTrack;
    final pick = _shufflePick;
    if (pick != null &&
        pick.id != current?.id &&
        queue.contains(pick) &&
        !_shufflePlayed.contains(pick.id) &&
        !_isHidden(pick)) {
      return pick;
    }
    List<MusicTrack> fresh() => [
      for (var i = 0; i < queue.length; i++)
        if (i != state.currentIndex &&
            !_isHidden(queue[i]) &&
            !_shufflePlayed.contains(queue[i].id))
          queue[i],
    ];
    var candidates = fresh();
    if (candidates.isEmpty) {
      // Everything has played: start a new round.
      _shufflePlayed
        ..clear()
        ..addAll([?current?.id]);
      candidates = fresh();
    }
    if (candidates.isEmpty) return null;
    return _shufflePick = candidates[_random.nextInt(candidates.length)];
  }

  /// The next few songs that will play (not hidden), in order.
  @visibleForTesting
  List<MusicTrack> upcoming({int count = 3}) {
    final queue = state.queue;
    if (queue.isEmpty || state.repeatMode == PlaybackRepeatMode.one) {
      return const [];
    }
    if (state.isShuffle) {
      final pick = _shuffleNext();
      return pick == null ? const [] : [pick];
    }
    final result = <MusicTrack>[];
    for (var step = 1; step < queue.length && result.length < count; step++) {
      var i = state.currentIndex + step;
      if (i >= queue.length) {
        if (state.repeatMode != PlaybackRepeatMode.all) break;
        i %= queue.length;
      }
      if (!_isHidden(queue[i])) result.add(queue[i]);
    }
    return result;
  }

  /// Gets the streams of the next few songs ready while this one plays, so
  /// skipping (even a couple of songs ahead) starts at once.
  void _prefetchUpcoming() {
    for (final track in upcoming()) {
      if (_savedStream(track) == null) prefetch(track);
    }
  }

  Timer? _upcomingTimer;

  /// The songs coming up changed (queue edited, shuffle switched): get their
  /// streams ready too, once the edits settle.
  void _upcomingChanged() {
    if (_remoteSend != null || !state.hasTrack) return;
    _upcomingTimer?.cancel();
    _upcomingTimer = Timer(const Duration(seconds: 1), _prefetchUpcoming);
  }

  int _refreshedFor = -1;

  /// Shortly before the song ends, checks the next songs' streams again: a
  /// link looked up long ago may be close to expiring, and the queue may
  /// have changed since the song started.
  void _maybeRefreshUpcoming(Duration position) {
    if (_refreshedFor == _playRequest || state.duration <= Duration.zero) {
      return;
    }
    if (state.duration - position > const Duration(seconds: 45)) return;
    _refreshedFor = _playRequest;
    _prefetchUpcoming();
  }

  /// Counts real playback time, ignoring seeks and buffering jumps.
  void _recordListeningProgress(Duration position) {
    final track = state.currentTrack;
    if (track == null || !state.isPlaying || state.isBuffering) {
      _lastStatsPosition = position;
      return;
    }
    if (position <= _lastStatsPosition ||
        position - _lastStatsPosition > const Duration(seconds: 3)) {
      _lastStatsPosition = position;
      return;
    }
    final seconds = (position - _lastStatsPosition).inSeconds;
    if (seconds > 0) {
      _ref.read(listeningStatsProvider.notifier).addListening(track, seconds);
      _lastStatsPosition += Duration(seconds: seconds);
    }
  }

  /// Shows a short message under the song in the player bar.
  void showNotice(String message) {
    state = state.copyWith(notice: message);
  }

  Future<void> togglePlayPause() async {
    if (_listenGuest) {
      _listenToggle?.call();
      return;
    }
    if (_remoteSend != null) {
      if (!state.hasTrack) return;
      _remoteSend!({'action': state.isPlaying ? 'pause' : 'play'});
      _setRemotePlaying(!state.isPlaying);
      return;
    }
    // Still looking up the stream; it will start on its own
    if (_resolving) return;
    if (await _startRestoredSong()) return;
    if (state.currentTrack == null) {
      if (state.queue.isNotEmpty) {
        await playTrack(state.queue.first);
      }
      return;
    }
    await _player.playOrPause();
  }

  Future<void> play() async {
    if (_listenGuest) {
      _listenPlay?.call();
      return;
    }
    if (_remoteSend != null) {
      _remoteSend!({'action': 'play'});
      _setRemotePlaying(true);
      return;
    }
    if (await _startRestoredSong()) return;
    await _player.play();
  }

  /// The song restored at startup isn't loaded into the player until it's
  /// first played; loads it and continues where it was left.
  Future<bool> _startRestoredSong() async {
    final at = _pendingRestore;
    final track = state.currentTrack;
    if (at == null || track == null) return false;
    _pendingRestore = null;
    await playTrack(track, newQueue: state.queue, startAt: at);
    return true;
  }

  Future<void> pause() async {
    if (_listenGuest) {
      _listenPause?.call();
      return;
    }
    if (_remoteSend != null) {
      _remoteSend!({'action': 'pause'});
      _setRemotePlaying(false);
      return;
    }
    await _player.pause();
  }

  Future<void> seek(Duration position) async {
    // The host owns the timeline while listening along
    if (_listenGuest) return;
    if (_remoteSend != null) {
      _remoteSend!({'action': 'seek', 'positionMs': position.inMilliseconds});
      _remoteBase = position;
      _remoteBaseAt = DateTime.now();
      state = state.copyWith(position: position);
      return;
    }
    state = state.copyWith(position: position);
    _positionUpdatedAt = DateTime.now();
    if (_pendingRestore != null) {
      // Not loaded yet: start from here when played
      _pendingRestore = position;
      _scheduleSave(immediately: true);
      return;
    }
    await _player.seek(position);
  }

  bool _isHidden(MusicTrack track) =>
      _ref.read(libraryControllerProvider).isTrackHidden(track);

  /// Plays the next song in the queue, skipping hidden ones.
  Future<void> next() async {
    if (_listenGuest) return;
    if (_remoteSend != null) {
      _remoteSend!({'action': 'next'});
      return;
    }
    final queue = state.queue;
    if (queue.isEmpty) return;

    if (state.isShuffle) {
      final pick = _shuffleNext();
      _shufflePick = null;
      if (pick != null) await playTrack(pick);
      return;
    }

    for (var step = 1; step <= queue.length; step++) {
      var i = state.currentIndex + step;
      if (i >= queue.length) {
        if (state.repeatMode != PlaybackRepeatMode.all) {
          final before = _playRequest;
          try {
            await _continueWithRecommended();
          } catch (_) {}
          if (_playRequest != before || !state.autoplay) return;
          // Nothing recommended: start the list over rather than going quiet.
          for (final t in queue) {
            if (!_isHidden(t)) {
              await playTrack(t);
              return;
            }
          }
          return;
        }
        i %= queue.length;
      }
      if (!_isHidden(queue[i])) {
        await playTrack(queue[i]);
        return;
      }
    }
  }

  MusicTrack? _nextForCrossfade() {
    if (state.isShuffle ||
        state.repeatMode == PlaybackRepeatMode.one ||
        state.queue.isEmpty)
      return null;
    for (var step = 1; step <= state.queue.length; step++) {
      var index = state.currentIndex + step;
      if (index >= state.queue.length) {
        if (state.repeatMode != PlaybackRepeatMode.all) return null;
        index %= state.queue.length;
      }
      if (!_isHidden(state.queue[index])) return state.queue[index];
    }
    return null;
  }

  bool _gaplessTransition = false;

  /// Hands over to the next song just before the file ends. This is as close
  /// to gapless as streaming sources allow: the next stream is already
  /// prefetched, so the hand-off has no lookup delay.
  void _maybeStartGapless(Duration position) {
    if (state.sleepAfterTrack) return;
    if (_listenGuest ||
        !state.gapless ||
        _gaplessTransition ||
        _crossfading ||
        state.crossfadeSeconds > 0 ||
        _remoteSend != null ||
        !state.isPlaying ||
        state.repeatMode == PlaybackRepeatMode.one ||
        state.duration <= Duration.zero)
      return;
    if (_songEnd - position > const Duration(milliseconds: 350)) return;
    final nextTrack = _nextForCrossfade();
    if (nextTrack == null) return;
    _gaplessTransition = true;
    unawaited(
      playTrack(
        nextTrack,
        newQueue: state.queue,
        source: state.source,
        fromCrossfade: true,
      ).whenComplete(() => _gaplessTransition = false),
    );
  }

  void _maybeStartCrossfade(Duration position) {
    if (state.sleepAfterTrack) return; // the sleep timer stops at the end
    if (_listenGuest ||
        _crossfading ||
        _remoteSend != null ||
        !state.isPlaying ||
        state.crossfadeSeconds <= 0)
      return;
    if (state.duration <= Duration.zero ||
        _songEnd - position > Duration(seconds: state.crossfadeSeconds))
      return;
    final nextTrack = _nextForCrossfade();
    if (nextTrack != null) unawaited(_crossfadeTo(nextTrack));
  }

  Future<void> _crossfadeTo(MusicTrack nextTrack) async {
    _crossfading = true;
    final generation = ++_fadeGeneration;
    final half = Duration(milliseconds: state.crossfadeSeconds * 500);
    const steps = 10;
    final step = Duration(
      milliseconds: math.max(25, half.inMilliseconds ~/ steps),
    );
    final targetVolume = state.volume;
    for (var i = 1; i <= steps; i++) {
      await Future<void>.delayed(step);
      if (generation != _fadeGeneration) return;
      await _player.setVolume(_mpvVolume(targetVolume * (steps - i) / steps));
    }
    await playTrack(
      nextTrack,
      newQueue: state.queue,
      source: state.source,
      fromCrossfade: true,
    );
    for (var i = 1; i <= steps; i++) {
      await Future<void>.delayed(step);
      if (generation != _fadeGeneration) return;
      await _player.setVolume(_mpvVolume(targetVolume * i / steps));
    }
    _crossfading = false;
  }

  void _cancelCrossfade() {
    _fadeGeneration++;
    if (_crossfading) {
      _crossfading = false;
      _player.setVolume(_mpvVolume(state.volume)).ignore();
    }
  }

  /// At the end of a playlist (or Liked songs), carries on with songs
  /// recommended for it, if autoplay is on.
  Future<void> _continueWithRecommended() async {
    final source = state.source;
    if (state.isRadio) {
      await _topUpRadio(playNext: true);
      return;
    }
    if (!state.autoplay || source == null) return;
    final tracks = tracksOfSource(_ref.read(libraryControllerProvider), source);
    final found = await _ref
        .read(recommendationServiceProvider)
        .forTracks(tracks);
    final inQueue = {for (final t in state.queue) t.id};
    final more = [
      for (final t in found)
        if (!inQueue.contains(t.id) && !_isHidden(t)) t,
    ];
    if (more.isEmpty || state.source != source) return;
    state = state.copyWith(queue: [...state.queue, ...more]);
    await playTrack(more.first);
  }

  /// Restarts the song if it's more than 3 seconds in, otherwise plays the
  /// previous song in the queue, skipping hidden ones.
  Future<void> previous() async {
    if (_listenGuest) return;
    if (_remoteSend != null) {
      _remoteSend!({'action': 'previous'});
      return;
    }
    final queue = state.queue;
    if (queue.isEmpty) return;

    if (state.position.inSeconds > 3) {
      await seek(Duration.zero);
      return;
    }

    for (var step = 1; step <= queue.length; step++) {
      var i = state.currentIndex - step;
      if (i < 0) {
        if (state.repeatMode != PlaybackRepeatMode.all) return;
        i += queue.length;
      }
      if (!_isHidden(queue[i])) {
        await playTrack(queue[i]);
        return;
      }
    }
  }

  void _onTrackCompleted() {
    // The host decides what plays next
    if (_listenGuest) return;
    if (_crossfading || _gaplessTransition) return;
    if (state.sleepAfterTrack) {
      _sleepNow();
      return;
    }
    if (state.repeatMode == PlaybackRepeatMode.one) {
      seek(Duration.zero);
      play();
    } else {
      next();
    }
  }

  Future<void> setVolume(double volume) async {
    final clamped = volume.clamp(0.0, 1.0);
    state = state.copyWith(volume: clamped);
    if (_remoteSend != null) {
      _remoteSend!({'action': 'volume', 'volume': clamped});
      return;
    }
    await _player.setVolume(_mpvVolume(clamped));
    await _prefs?.setDouble(_prefVolume, clamped);
  }

  Future<void> setSpeed(double speed) async {
    // Changing speed would drift away from the host
    if (_listenGuest) return;
    final clamped = speed.clamp(0.5, 2.0);
    state = state.copyWith(speed: clamped);
    await _prefs?.setDouble(_prefSpeed, clamped);
    await _applyPitchCorrection();
    await _player.setRate(clamped);
  }

  /// The host's speed while following a listen along. Unlike [setSpeed] it
  /// does not change this device's saved speed, so leaving the room puts the
  /// guest's own speed back.
  Future<void> listenSetSpeed(double speed) async {
    final clamped = speed.clamp(0.5, 2.0);
    if ((state.speed - clamped).abs() < 0.005) return;
    state = state.copyWith(speed: clamped);
    await _applyPitchCorrection();
    await _player.setRate(clamped);
  }

  /// When off, slowing the song down also lowers the voice; that natural
  /// tape effect avoids the robotic time-stretching sound at 0.5×.
  Future<void> setPreservePitch(bool preserve) async {
    if (state.preservePitch == preserve) return;
    state = state.copyWith(preservePitch: preserve);
    _settingsChanged();
    await _prefs?.setBool(_prefPreservePitch, preserve);
    await _applyPitchCorrection();
    if ((state.speed - 1.0).abs() < 0.01) {
      await _player.setRate(state.speed);
      return;
    }
    // mpv keeps the automatic scaletempo2 filter once it has inserted it;
    // changing the option alone does not remove it. Reopening the current
    // stream rebuilds the chain so the new mode is audible right away.
    if (!await _reloadForPitchChange()) {
      await _player.setRate(state.speed);
    }
  }

  Future<bool> _reloadForPitchChange() async {
    final playable = _currentPlayable;
    final track = state.currentTrack;
    if (playable == null || track == null || _reloadingForPitch) return false;
    final position = _player.state.position > Duration.zero
        ? _player.state.position
        : state.position;
    final wasPlaying = state.isPlaying;
    if (!wasPlaying && position <= Duration.zero) return false;

    _reloadingForPitch = true;
    final request = _playRequest;
    state = state.copyWith(isBuffering: true);
    try {
      await _player.open(Media(playable.streamUrl), play: false);
      if (request != _playRequest || state.currentTrack?.id != track.id) {
        return false;
      }
      if (position > Duration.zero) {
        await _player.stream.duration
            .firstWhere((d) => d > Duration.zero)
            .timeout(
              const Duration(seconds: 10),
              onTimeout: () => Duration.zero,
            );
        if (request != _playRequest || state.currentTrack?.id != track.id) {
          return false;
        }
        await _player.seek(position);
      }
      await _applyPitchCorrection();
      await _player.setRate(state.speed);
      if (wasPlaying) await _player.play();
      state = state.copyWith(isBuffering: false, isPlaying: wasPlaying);
      return true;
    } catch (error) {
      debugPrint('[AudioPlayerController] Could not reload for pitch: $error');
      state = state.copyWith(isBuffering: false);
      return false;
    } finally {
      _reloadingForPitch = false;
    }
  }

  Future<void> _applyPitchCorrection() async {
    final platform = _player.platform;
    if (platform is! NativePlayer) return;
    try {
      await platform.setProperty(
        'audio-pitch-correction',
        state.preservePitch ? 'yes' : 'no',
      );
    } catch (error) {
      debugPrint(
        '[AudioPlayerController] Could not set pitch correction: $error',
      );
    }
  }

  /// Swaps a song's metadata in the current queue and history after it was
  /// edited (for example a local file's tags or cover).
  void replaceTrackMetadata(MusicTrack updated) {
    MusicTrack swap(MusicTrack track) =>
        track.id == updated.id ? updated : track;
    state = state.copyWith(
      currentTrack: state.currentTrack?.id == updated.id ? updated : null,
      queue: [for (final track in state.queue) swap(track)],
      history: [for (final track in state.history) swap(track)],
    );
    _scheduleSave(immediately: true);
  }

  void toggleShuffle() => setShuffle(!state.isShuffle);

  void setShuffle(bool on) {
    state = state.copyWith(isShuffle: on);
    _shufflePick = null;
    _shufflePlayed
      ..clear()
      ..addAll([?state.currentTrack?.id]);
    _upcomingChanged();
    _remoteSend?.call({'action': 'shuffle', 'on': on});
  }

  void togglePlaybackRepeatMode() {
    final next = switch (state.repeatMode) {
      PlaybackRepeatMode.off => PlaybackRepeatMode.all,
      PlaybackRepeatMode.all => PlaybackRepeatMode.one,
      PlaybackRepeatMode.one => PlaybackRepeatMode.off,
    };
    setRepeatMode(next);
  }

  void setRepeatMode(PlaybackRepeatMode mode) {
    state = state.copyWith(repeatMode: mode);
    _remoteSend?.call({'action': 'repeat', 'mode': mode.name});
  }

  /// Whether to keep playing recommended songs after a playlist ends.
  void setAutoplay(bool on) {
    state = state.copyWith(autoplay: on);
    _prefs?.setBool(_prefAutoplay, on);
    _settingsChanged();
    _remoteSend?.call({'action': 'autoplay', 'on': on});
  }

  void setCrossfadeSeconds(int seconds) {
    final value = seconds.clamp(0, 12);
    state = state.copyWith(crossfadeSeconds: value);
    _prefs?.setInt(_prefCrossfade, value);
    _settingsChanged();
    _remoteSend?.call({'action': 'crossfade', 'seconds': value});
  }

  Future<void> setNormalizeVolume(bool on) async {
    state = state.copyWith(normalizeVolume: on);
    _settingsChanged();
    await _prefs?.setBool(_prefNormalize, on);
    if (on) {
      await _startAnalysisNow();
    } else if (_loudnessGainDb != 0) {
      _loudnessGainDb = 0;
      _applyGain();
    }
  }

  double _lastBassBoost = 12.0;

  Future<void> setBassBoost(double decibels) async {
    final value = decibels.clamp(0.0, 12.0);
    if (value > 0) _lastBassBoost = value;
    state = state.copyWith(bassBoost: value);
    _settingsChanged();
    await _prefs?.setDouble(_prefBass, value);
    await _applyAudioFilters();
  }

  Future<void> toggleBassBoost() =>
      setBassBoost(state.bassBoost > 0 ? 0.0 : _lastBassBoost);

  Future<void> setEqualizerPreset(AudioEqualizerPreset preset) async {
    state = state.copyWith(
      equalizer: preset,
      equalizerGains: preset == AudioEqualizerPreset.custom
          ? state.equalizerGains
          : preset.gains,
    );
    _settingsChanged();
    await _prefs?.setString(_prefEqualizer, preset.name);
    await _applyAudioFilters();
  }

  /// Sets one band of the equalizer (switching to the Custom preset).
  Future<void> setEqualizerBand(int band, double gain) async {
    if (band < 0 || band >= equalizerBands.length) return;
    final gains = [...state.equalizerGains];
    gains[band] = gain.clamp(-equalizerRange, equalizerRange);
    state = state.copyWith(
      equalizer: AudioEqualizerPreset.custom,
      equalizerGains: gains,
    );
    _settingsChanged();
    await _prefs?.setString(_prefEqualizer, AudioEqualizerPreset.custom.name);
    await _prefs?.setString(_prefEqualizerGains, jsonEncode(gains));
    _filterDebounce?.cancel();
    // Dragging a slider fires many changes; rebuilding mpv's filter chain
    // for each one makes the audio stutter
    _filterDebounce = Timer(
      const Duration(milliseconds: 120),
      _applyAudioFilters,
    );
  }

  Timer? _filterDebounce;

  Future<void> setTrimSilence(bool on) async {
    state = state.copyWith(trimSilence: on);
    _settingsChanged();
    await _prefs?.setBool(_prefTrimSilence, on);
    if (on) await _startAnalysisNow();
  }

  /// After turning on silence skipping or normalization: get ffmpeg if
  /// needed and analyse the song already playing.
  Future<void> _startAnalysisNow() async {
    await _analysis.ffmpeg.ensure();
    final track = state.currentTrack;
    if (track == null || _remoteSend != null) return;
    final saved = _savedStream(track);
    final playable = track.source == TrackSource.localFile
        ? track
        : (saved ?? await _resolved[track.id]?.result);
    if (playable != null) unawaited(_analyzeCurrent(_playRequest, playable));
  }

  void setGapless(bool on) {
    state = state.copyWith(gapless: on);
    _prefs?.setBool(_prefGapless, on);
    _settingsChanged();
  }

  // ---------------------------------------------------------------------------
  // Sync: sound settings, and what this device played last

  bool _syncStarted = false;

  /// When this device's song, queue or position last changed.
  DateTime _sessionAt = DateTime.fromMillisecondsSinceEpoch(0);
  static const _prefSessionAt = 'ascent_last_session_at';

  /// When this device last played (or changed) something, for deciding
  /// whether another device's session is newer.
  DateTime get sessionUpdatedAt => _sessionAt;

  Future<void> _startSync() async {
    if (_syncStarted) return;
    _syncStarted = true;
    _sessionAt = DateTime.fromMillisecondsSinceEpoch(
      _prefs?.getInt(_prefSessionAt) ?? 0,
    );
    final sync = _ref.read(syncControllerProvider.notifier);
    sync.syncValue(
      'playback',
      read: playbackSettings,
      apply: (v) {
        if (v is Map) applyPlaybackSettings(Map<String, dynamic>.from(v));
      },
    );
    final me = await sync.deviceIdReady;
    final device = await DeviceInfo.local();
    if (!mounted) return;
    sync.syncValue(
      'session:$me',
      read: () {
        final track = state.currentTrack;
        if (track == null || _remoteSend != null) return null;
        return {
          ...snapshot(),
          'playing': false,
          'buffering': false,
          'device': device.name,
          'platform': device.platform,
          'at': _sessionAt.millisecondsSinceEpoch,
        };
      },
      apply: (_) {}, // only this device changes its own session
    );
  }

  void _settingsChanged() {
    if (_syncStarted && _remoteSend == null) {
      _ref.read(syncControllerProvider.notifier).valueChanged();
    }
  }

  /// The song, queue or position changed: other devices learn about it soon
  /// after a song change or pause, at most every minute while playing.
  void _sessionChanged({required bool soon}) {
    if (!_syncStarted || state.currentTrack == null) return;
    _sessionAt = DateTime.now();
    _ref
        .read(syncControllerProvider.notifier)
        .valueChanged(
          delay: soon ? const Duration(seconds: 3) : const Duration(minutes: 1),
        );
  }

  /// The sound settings that are the same on all the user's devices (not
  /// volume: that depends on the device).
  Map<String, Object?> playbackSettings() => {
    'autoplay': state.autoplay,
    'crossfadeSeconds': state.crossfadeSeconds,
    'normalize': state.normalizeVolume,
    'bassBoost': state.bassBoost,
    'equalizer': state.equalizer.name,
    'gains': state.equalizerGains,
    'gapless': state.gapless,
    'trimSilence': state.trimSilence,
  };

  /// Sound settings changed on another device.
  Future<void> applyPlaybackSettings(Map<String, dynamic> s) async {
    final preset =
        AudioEqualizerPreset.values.asNameMap()[s['equalizer']] ??
        state.equalizer;
    final rawGains = s['gains'];
    final gains = rawGains is List && rawGains.length == equalizerBands.length
        ? [for (final g in rawGains) (g as num).toDouble()]
        : state.equalizerGains;
    final wasAnalyzing = state.normalizeVolume || state.trimSilence;
    state = state.copyWith(
      autoplay: s['autoplay'] as bool? ?? state.autoplay,
      crossfadeSeconds:
          (s['crossfadeSeconds'] as num?)?.toInt().clamp(0, 12) ??
          state.crossfadeSeconds,
      normalizeVolume: s['normalize'] as bool? ?? state.normalizeVolume,
      bassBoost:
          (s['bassBoost'] as num?)?.toDouble().clamp(0.0, 12.0) ??
          state.bassBoost,
      equalizer: preset,
      equalizerGains: gains,
      gapless: s['gapless'] as bool? ?? state.gapless,
      trimSilence: s['trimSilence'] as bool? ?? state.trimSilence,
    );
    final prefs = _prefs;
    if (prefs != null) {
      await prefs.setBool(_prefAutoplay, state.autoplay);
      await prefs.setInt(_prefCrossfade, state.crossfadeSeconds);
      await prefs.setBool(_prefNormalize, state.normalizeVolume);
      await prefs.setDouble(_prefBass, state.bassBoost);
      await prefs.setString(_prefEqualizer, state.equalizer.name);
      await prefs.setString(_prefEqualizerGains, jsonEncode(gains));
      await prefs.setBool(_prefGapless, state.gapless);
      await prefs.setBool(_prefTrimSilence, state.trimSilence);
    }
    await _applyPitchCorrection();
    await _applyAudioFilters();
    if (!state.normalizeVolume && _loudnessGainDb != 0) {
      _loudnessGainDb = 0;
      _applyGain();
    }
    // Silence skipping and normalization need ffmpeg (Windows only)
    if (!wasAnalyzing &&
        (state.normalizeVolume || state.trimSilence) &&
        !Platform.isAndroid) {
      await _startAnalysisNow();
    }
  }

  /// Carries on with what another device played last ([session] from
  /// [SyncState.sessions]), from where it was.
  Future<void> continueSession(Map<String, dynamic> session) =>
      takeOver({...session, 'playing': true});

  Future<void> _applyAudioFilters() async {
    final filters = audioFilterChain(
      gains: state.equalizerGains,
      bassBoost: state.bassBoost,
    );
    _applyGain();
    final platform = _player.platform;
    if (platform is NativePlayer) {
      try {
        await platform.setProperty('af', filters.join(','));
      } catch (error) {
        debugPrint(
          '[AudioPlayerController] Could not apply audio filters: $error',
        );
      }
    }
  }

  /// mpv's audio filter list for these settings. media_kit's libmpv only
  /// has the equalizer filter (no limiter, loudness or silence filters), so
  /// those are done with volume and [AudioAnalysisService] instead.
  @visibleForTesting
  static List<String> audioFilterChain({
    required List<double> gains,
    required double bassBoost,
  }) {
    final filters = <String>[];
    for (var i = 0; i < equalizerBands.length && i < gains.length; i++) {
      final gain = gains[i];
      if (gain.abs() < 0.1) continue;
      filters.add(
        'equalizer=f=${equalizerBands[i]}:t=o:w=1:g=${gain.toStringAsFixed(1)}',
      );
    }
    if (bassBoost > 0.05) {
      // Non-overlapping hard bass curve: deep sub-bass + clean kick punch,
      // anti-mud carve at 240 Hz, and subtle clarity lift without clipping.
      final t = (bassBoost / 12.0).clamp(0.0, 1.0);
      filters.addAll([
        'equalizer=f=45:t=q:w=0.9:g=${(9.5 * t).toStringAsFixed(1)}',
        'equalizer=f=90:t=q:w=1.2:g=${(5.5 * t).toStringAsFixed(1)}',
        'equalizer=f=240:t=q:w=1.3:g=${(-3.0 * t).toStringAsFixed(1)}',
        'equalizer=f=4200:t=q:w=1.4:g=${(1.5 * t).toStringAsFixed(1)}',
      ]);
    }
    return filters;
  }

  /// Volume change (dB) for the current song: loudness normalization, plus
  /// headroom so boosts don't clip.
  double _loudnessGainDb = 0;

  double get _gainDb {
    var eqBoost = 0.0;
    for (final g in state.equalizerGains) {
      if (g > eqBoost) eqBoost = g;
    }
    final bassHeadroom = (state.bassBoost / 12.0).clamp(0.0, 1.0) * 5.5;
    return _loudnessGainDb - eqBoost * 0.5 - bassHeadroom;
  }

  /// mpv's volume for a user volume of [volume] (0..1). mpv's volume curve
  /// is cubic, so a gain of g dB is a factor of 10^(g/60) on the value.
  double _mpvVolume(double volume) =>
      (volume * 100 * math.pow(10, _gainDb / 60)).clamp(0.0, 130.0);

  /// Re-applies the volume after the gain changed.
  void _applyGain() {
    if (_remoteSend != null || _crossfading || _sleepFading) return;
    _player.setVolume(_mpvVolume(state.volume)).ignore();
  }

  final AudioAnalysisService _analysis = AudioAnalysisService(FfmpegService());

  /// Where the current song's trailing silence starts (with "skip silence").
  Duration? _trailingSilence;
  int _silenceSkippedRequest = -1;

  /// The song's end for crossfade / gapless: where its trailing silence
  /// starts when that is being skipped.
  Duration get _songEnd {
    final silence = _trailingSilence;
    return state.trimSilence && silence != null && silence < state.duration
        ? silence
        : state.duration;
  }

  /// Measures silence and loudness of the song that just started, then
  /// skips leading silence and evens out its volume.
  Future<void> _analyzeCurrent(int request, MusicTrack playable) async {
    final silence = state.trimSilence;
    final loudness = state.normalizeVolume;
    if (!silence && !loudness) return;
    final result = await _analysis.analyze(
      playable.id,
      playable.localFilePath ?? playable.streamUrl,
      state.duration > Duration.zero ? state.duration : playable.duration,
      silence: silence,
      loudness: loudness,
    );
    if (result == null || request != _playRequest) return;
    if (silence) {
      _trailingSilence = result.trailingSilenceStart;
      final lead = result.leadingSilenceEnd;
      if (lead != null &&
          state.position < lead - const Duration(milliseconds: 300)) {
        debugPrint(
          '[AudioPlayerController] Skipping ${lead.inMilliseconds} ms of silence',
        );
        await seek(lead);
      }
    }
    if (loudness && result.loudness != null) {
      // Aim for -14 LUFS (streaming services' level); quiet songs can only
      // be raised a little before mpv's 130% volume ceiling
      _loudnessGainDb = (-14 - result.loudness!).clamp(-12.0, 4.0);
      _applyGain();
    }
  }

  /// With "skip silence": moves on once the song reaches its trailing
  /// silence.
  void _maybeSkipSilence(Duration position) {
    final silence = _trailingSilence;
    if (!state.trimSilence ||
        silence == null ||
        position < silence ||
        _silenceSkippedRequest == _playRequest ||
        _crossfading ||
        _gaplessTransition ||
        _remoteSend != null ||
        !state.isPlaying) {
      return;
    }
    _silenceSkippedRequest = _playRequest;
    debugPrint('[AudioPlayerController] Skipping trailing silence');
    _onTrackCompleted();
  }

  // ---------------------------------------------------------------------------
  // Sleep timer

  Timer? _sleepTimer;

  /// Pauses playback after [after] (fading out over the last 10 seconds),
  /// or when the current song ends with [endOfTrack]. Null turns it off.
  void setSleepTimer(Duration? after, {bool endOfTrack = false}) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    if (after == null && !endOfTrack) {
      final wasFading = _sleepFading;
      _sleepFading = false;
      state = state.copyWith(clearSleep: true);
      if (wasFading) _player.setVolume(_mpvVolume(state.volume)).ignore();
      return;
    }
    if (endOfTrack) {
      state = state.copyWith(clearSleep: true);
      state = state.copyWith(sleepAfterTrack: true);
      return;
    }
    final at = DateTime.now().add(after!);
    state = state.copyWith(clearSleep: true);
    state = state.copyWith(sleepAt: at);
    _sleepTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      _sleepTick(at);
    });
  }

  bool _sleepFading = false;

  void _sleepTick(DateTime at) {
    final left = at.difference(DateTime.now());
    const fade = Duration(seconds: 10);
    if (left <= Duration.zero) {
      _sleepNow();
    } else if (left < fade && state.isPlaying && _remoteSend == null) {
      _sleepFading = true;
      final factor = left.inMilliseconds / fade.inMilliseconds;
      _player.setVolume(_mpvVolume(state.volume * factor)).ignore();
    }
  }

  /// The sleep timer ran out: pause and put the volume back for next time.
  Future<void> _sleepNow() async {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    state = state.copyWith(clearSleep: true);
    await pause();
    _sleepFading = false;
    await _player.setVolume(_mpvVolume(state.volume));
  }

  // ---------------------------------------------------------------------------
  // Radio

  int _radioRound = 0;

  /// Starts an endless radio from [seeds] (a song, or an artist's top
  /// songs): similar songs keep being added as it plays.
  Future<void> startRadio(List<MusicTrack> seeds, {required String id}) async {
    if (seeds.isEmpty) return;
    _radioRound = 0;
    final found = await _ref
        .read(recommendationServiceProvider)
        .forTracks(seeds, limit: 25);
    final first = seeds.first;
    final queue = [
      first,
      for (final t in found)
        if (t.id != first.id && !_isHidden(t)) t,
    ];
    setShuffle(false);
    await playTrack(first, newQueue: queue, source: 'radio:$id');
  }

  bool _toppingUpRadio = false;

  /// Keeps a radio's queue a few songs ahead.
  Future<void> _topUpRadio({bool playNext = false}) async {
    if (!state.isRadio || _toppingUpRadio) return;
    final remaining = state.queue.length - state.currentIndex - 1;
    if (!playNext && remaining > 3) return;
    _toppingUpRadio = true;
    try {
      final source = state.source;
      // Seeded by what played recently, so the radio drifts naturally
      final start = math.max(0, state.currentIndex - 9);
      final seeds = state.queue.sublist(
        start,
        math.min(state.queue.length, state.currentIndex + 1),
      );
      final found = await _ref
          .read(recommendationServiceProvider)
          .forTracks(seeds, limit: 20, round: ++_radioRound);
      if (state.source != source) return;
      final inQueue = {for (final t in state.queue) t.id};
      final more = [
        for (final t in found)
          if (!inQueue.contains(t.id) && !_isHidden(t)) t,
      ];
      if (more.isEmpty) return;
      state = state.copyWith(queue: [...state.queue, ...more]);
      if (playNext) await playTrack(more.first);
    } finally {
      _toppingUpRadio = false;
    }
  }

  /// Plays a whole playlist (or Liked songs) from the top, or in random
  /// order with [shuffle].
  Future<void> playAll(
    List<MusicTrack> tracks, {
    String? source,
    bool shuffle = false,
  }) async {
    final playable = [
      for (final t in tracks)
        if (!_isHidden(t)) t,
    ];
    if (playable.isEmpty) return;
    setShuffle(shuffle);
    final first = shuffle
        ? playable[_random.nextInt(playable.length)]
        : playable.first;
    await playTrack(first, newQueue: tracks, source: source);
  }

  void addToQueue(MusicTrack track) => addAllToQueue([track]);

  void insertNextInQueue(MusicTrack track) => insertAllNext([track]);

  /// Adds songs to the end of the queue.
  void addAllToQueue(List<MusicTrack> tracks) {
    if (tracks.isEmpty) return;
    if (_remoteSend != null) {
      _remoteSend!({
        'action': 'queueAdd',
        'tracks': [for (final t in tracks.take(100)) t.toJson()],
      });
    } else if (!state.hasTrack) {
      playTrack(tracks.first, newQueue: tracks);
      return;
    }
    state = state.copyWith(queue: [...state.queue, ...tracks]);
    _upcomingChanged();
  }

  /// Puts songs right after the current one.
  void insertAllNext(List<MusicTrack> tracks) {
    if (tracks.isEmpty) return;
    if (_remoteSend != null) {
      _remoteSend!({
        'action': 'queueNext',
        'tracks': [for (final t in tracks.take(100)) t.toJson()],
      });
    } else if (!state.hasTrack) {
      playTrack(tracks.first, newQueue: tracks);
      return;
    }
    final insertIdx = state.currentIndex >= 0 ? state.currentIndex + 1 : 0;
    final updated = List<MusicTrack>.from(state.queue)
      ..insertAll(insertIdx, tracks);
    state = state.copyWith(queue: updated);
    _upcomingChanged();
  }

  void removeFromQueue(int index) {
    if (index < 0 || index >= state.queue.length) return;
    if (_remoteSend != null) {
      _remoteSend!({'action': 'queueRemove', 'index': index});
      if (index == state.currentIndex) return; // the other device moves on
    }
    _rememberQueueUndo();
    final updated = List<MusicTrack>.from(state.queue)..removeAt(index);
    int newIndex = state.currentIndex;
    if (index < state.currentIndex) {
      newIndex--;
    } else if (index == state.currentIndex) {
      if (updated.isEmpty) {
        state = state.copyWith(
          clearCurrentTrack: true,
          queue: [],
          currentIndex: -1,
        );
        _player.stop();
        return;
      }
      newIndex = newIndex.clamp(0, updated.length - 1);
    }
    state = state.copyWith(queue: updated, currentIndex: newIndex);
  }

  void reorderQueue(int oldIndex, int newIndex) {
    if (oldIndex < 0 ||
        oldIndex >= state.queue.length ||
        newIndex < 0 ||
        newIndex >= state.queue.length) {
      return;
    }
    _remoteSend?.call({
      'action': 'queueReorder',
      'from': oldIndex,
      'to': newIndex,
    });
    final updated = List<MusicTrack>.from(state.queue);
    final item = updated.removeAt(oldIndex);
    updated.insert(newIndex, item);

    int newCurrent = state.currentIndex;
    if (state.currentIndex == oldIndex) {
      newCurrent = newIndex;
    } else if (oldIndex < state.currentIndex &&
        newIndex >= state.currentIndex) {
      newCurrent--;
    } else if (oldIndex > state.currentIndex &&
        newIndex <= state.currentIndex) {
      newCurrent++;
    }

    state = state.copyWith(queue: updated, currentIndex: newCurrent);
    _upcomingChanged();
  }

  void clearQueue() {
    _rememberQueueUndo();
    _remoteSend?.call({'action': 'queueClear'});
    state = state.copyWith(
      queue: state.currentTrack != null ? [state.currentTrack!] : [],
      currentIndex: 0,
    );
  }

  /// Removes everything after the current song.
  void clearUpcoming() {
    if (state.currentIndex < 0 || state.currentIndex >= state.queue.length) {
      return;
    }
    _rememberQueueUndo();
    final keep = state.queue.take(state.currentIndex + 1).toList();
    state = state.copyWith(queue: keep);
  }

  void _rememberQueueUndo() {
    _queueUndo = (
      queue: List<MusicTrack>.from(state.queue),
      index: state.currentIndex,
    );
  }

  /// Restores the queue to before the last remove/clear action.
  void undoQueueChange() {
    final undo = _queueUndo;
    if (undo == null) return;
    _queueUndo = null;
    state = state.copyWith(queue: undo.queue, currentIndex: undo.index);
  }

  bool get canUndoQueue => _queueUndo != null;

  // ---------------------------------------------------------------------------
  // Listen along (see listen_along_controller.dart)

  /// A track as guests get it: enough to find and play the song themselves,
  /// without this device's stream links, local file paths or library data.
  static Map<String, Object?>? _listenTrackJson(MusicTrack? track) {
    if (track == null) return null;
    return {
      'id': track.id,
      'title': track.title,
      'artist': track.artist,
      'album': track.album,
      'artUrl': track.artUrl,
      'durationMs': track.duration.inMilliseconds,
      'source': track.source.name,
      'extraMetadata': track.extraMetadata,
      'year': track.year,
    };
  }

  /// What the host sends to the room, at the moment it is sent.
  Map<String, Object?> listenSnapshot({String reason = 'tick'}) {
    final s = state;
    final queue = _queueWindow(s.queue, s.currentIndex);
    final index = s.currentTrack == null
        ? -1
        : queue.indexWhere((t) => t.id == s.currentTrack!.id);
    var position = _listenPosition;
    if (s.duration > Duration.zero && position > s.duration) {
      position = s.duration;
    }
    return {
      'track': _listenTrackJson(s.currentTrack),
      'queue': [for (final t in queue) ?_listenTrackJson(t)],
      'index': index,
      'positionMs': position.inMilliseconds,
      'durationMs': s.duration.inMilliseconds,
      'playing': s.isPlaying && !_resolving,
      'buffering': s.isBuffering || _resolving,
      'speed': s.speed,
      'shuffle': s.isShuffle,
      'repeat': s.repeatMode.name,
      'source': s.source,
      'reason': reason,
      'title': s.currentTrack?.title ?? '',
      'artist': s.currentTrack?.artist ?? '',
      'artUrl': s.currentTrack?.artUrl ?? '',
    };
  }

  /// The latest position mpv knows about, projected to now, also between
  /// state updates.
  Duration get _listenPosition {
    var position = _pendingRestore ?? livePosition;
    if (state.isPlaying && !_resolving) {
      final live = _player.state.position;
      if (live > position) position = live;
    }
    return position;
  }

  /// Makes this device follow a host. [onToggle], [onPlay] and [onPause] are
  /// what the play buttons and media keys do locally; [onLeft] runs when the
  /// user picks a song, which leaves the session.
  void beginListenGuest({
    required void Function() onToggle,
    required void Function() onPlay,
    required void Function() onPause,
    required void Function() onLeft,
  }) {
    _listenGuest = true;
    _listenToggle = onToggle;
    _listenPlay = onPlay;
    _listenPause = onPause;
    _listenLeft = onLeft;
    _cancelCrossfade();
    _pendingRestore = null;
  }

  void endListenGuest() {
    _listenGuest = false;
    _listenToggle = null;
    _listenPlay = null;
    _listenPause = null;
    _listenLeft = null;
  }

  bool get isListeningAlong => _listenGuest;

  /// The position right now. The player reports position in steps, so while
  /// playing this projects the last sample forward to avoid a constant lag.
  Duration get livePosition {
    final position = state.position;
    if (!state.isPlaying || _resolving || state.isBuffering) return position;
    final since = DateTime.now().difference(_positionUpdatedAt);
    if (since <= Duration.zero || since > const Duration(seconds: 2)) {
      return position;
    }
    return position + since * state.speed;
  }

  /// Seeking done by the listen along sync, which the guest can't veto.
  Future<void> listenSeek(Duration position) async {
    state = state.copyWith(position: position);
    _positionUpdatedAt = DateTime.now();
    try {
      await _player.seek(position);
    } catch (_) {}
  }

  Future<void> listenPlay() async {
    try {
      await _player.play();
    } catch (_) {}
  }

  Future<void> listenPause() async {
    try {
      await _player.pause();
    } catch (_) {}
  }

  /// The host edited the queue without changing the song.
  void updateListenQueue(List<MusicTrack> queue, int index) {
    if (queue.isEmpty) return;
    final nextIndex = index.clamp(0, queue.length - 1);
    if (nextIndex == state.currentIndex &&
        listEquals(
          [for (final t in queue) t.id],
          [for (final t in state.queue) t.id],
        )) {
      return;
    }
    state = state.copyWith(queue: queue, currentIndex: nextIndex);
  }

  /// The host is playing a song only their device has (a local file). Show
  /// it without trying to stream it here.
  Future<void> showUnplayableListenTrack(
    MusicTrack track, {
    required List<MusicTrack> queue,
    required int index,
    required Duration position,
    required String? source,
  }) async {
    ++_playRequest;
    _resolving = false;
    try {
      await _player.stop();
    } catch (_) {}
    _currentPlayable = null;
    state = state.copyWith(
      currentTrack: track,
      queue: queue,
      currentIndex: index < 0 ? 0 : index,
      position: position,
      duration: track.duration,
      buffered: Duration.zero,
      isPlaying: false,
      isBuffering: false,
      source: source,
      clearSource: source == null,
      notice: "This song is only on the host's device",
    );
    _ref.read(dynamicThemeProvider.notifier).updateFromTrack(track);
    _ref.read(lyricsControllerProvider.notifier).loadLyricsForTrack(track);
  }

  /// After a listen along: loads this device's own song again, paused where
  /// it was, without looking up a stream until play is pressed.
  Future<void> restoreLocalSession({
    MusicTrack? track,
    List<MusicTrack> queue = const [],
    int index = -1,
    Duration position = Duration.zero,
    String? source,
  }) async {
    ++_playRequest;
    _resolving = false;
    _cancelCrossfade();
    try {
      await _player.stop();
    } catch (_) {}
    _currentPlayable = null;
    if (track == null) {
      _pendingRestore = null;
      state = state.copyWith(
        clearCurrentTrack: true,
        queue: const [],
        currentIndex: -1,
        position: Duration.zero,
        duration: Duration.zero,
        buffered: Duration.zero,
        isPlaying: false,
        isBuffering: false,
        clearSource: true,
        clearNotice: true,
      );
    } else {
      _pendingRestore = position;
      state = state.copyWith(
        currentTrack: track,
        queue: queue,
        currentIndex: index < 0 ? 0 : index,
        position: position,
        duration: track.duration,
        buffered: Duration.zero,
        isPlaying: false,
        isBuffering: false,
        source: source,
        clearSource: source == null,
        clearNotice: true,
      );
      _ref.read(dynamicThemeProvider.notifier).updateFromTrack(track);
      _ref.read(lyricsControllerProvider.notifier).loadLyricsForTrack(track);
    }
    _saveNow();
  }

  // ---------------------------------------------------------------------------
  // Remote control (see connect_controller.dart)

  /// Up to 100 songs of [queue] around [index], for sending to another device.
  static List<MusicTrack> _queueWindow(List<MusicTrack> queue, int index) {
    if (queue.length <= 100) return queue;
    final start = math.max(0, math.min(index - 30, queue.length - 100));
    return queue.sublist(start, start + 100);
  }

  /// What this device is playing, for another device to show or take over.
  Map<String, Object?> snapshot() {
    final s = state;
    final queue = _queueWindow(s.queue, s.currentIndex);
    final index = s.currentTrack == null
        ? -1
        : queue.indexWhere((t) => t.id == s.currentTrack!.id);
    return {
      'track': s.currentTrack?.toJson(),
      'queue': [for (final t in queue) t.toJson()],
      'index': index,
      'positionMs': (_pendingRestore ?? s.position).inMilliseconds,
      'durationMs': s.duration.inMilliseconds,
      'playing': s.isPlaying,
      'buffering': s.isBuffering,
      'volume': s.volume,
      'shuffle': s.isShuffle,
      'repeat': s.repeatMode.name,
      'autoplay': s.autoplay,
      'crossfadeSeconds': s.crossfadeSeconds,
      'source': s.source,
    };
  }

  static MusicTrack? _trackFromJson(Object? json) =>
      json is Map ? MusicTrack.fromJson(Map<String, dynamic>.from(json)) : null;

  static List<MusicTrack> _tracksFromJson(Object? list) => [
    for (final t in (list is List ? list : const [])) ?_trackFromJson(t),
  ];

  static ({MusicTrack? track, List<MusicTrack> queue, int index}) _readSnapshot(
    Map<String, dynamic> snap,
  ) {
    final track = _trackFromJson(snap['track']);
    final queue = _tracksFromJson(snap['queue']);
    var index = (snap['index'] as num?)?.toInt() ?? -1;
    if (track != null &&
        (index < 0 || index >= queue.length || queue[index].id != track.id)) {
      index = queue.indexWhere((t) => t.id == track.id);
      if (index < 0) {
        queue.add(track);
        index = queue.length - 1;
      }
    }
    return (track: track, queue: queue, index: index);
  }

  /// Starts controlling another device: from now on playback commands go to
  /// it and [applyRemoteState] mirrors what it plays. Music here stops.
  void attachRemote({
    required String id,
    required String name,
    required void Function(Map<String, Object?> command) send,
    Map<String, dynamic>? snapshot,
  }) {
    if (_listenGuest) {
      _listenLeft?.call();
      endListenGuest();
    }
    final wasRemote = _remoteSend != null;
    if (!wasRemote && state.hasTrack)
      _saveNow(); // the song here, to come back to
    _remoteSend = send;
    ++_playRequest; // abandon a song still loading here
    _resolving = false;
    if (!wasRemote) {
      _pendingRestore = null;
      _player.stop();
    }
    state = state.copyWith(
      remoteDeviceId: id,
      remoteDeviceName: name,
      clearNotice: true,
    );
    if (snapshot != null) applyRemoteState(snapshot);
    _remoteTicker?.cancel();
    _remoteTicker = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!state.isPlaying || state.isBuffering) return;
      var pos =
          _remoteBase + DateTime.now().difference(_remoteBaseAt) * state.speed;
      if (state.duration > Duration.zero && pos > state.duration)
        pos = state.duration;
      state = state.copyWith(position: pos);
    });
  }

  void _saveNow() {
    _saveTimer?.cancel();
    _saveTimer = null;
    _saveSession();
  }

  /// Mirrors the controlled device's playback (from its [snapshot]).
  void applyRemoteState(Map<String, dynamic> snap) {
    if (_remoteSend == null) return;
    final read = _readSnapshot(snap);
    final changed = read.track?.id != state.currentTrack?.id;
    _remoteBase = Duration(
      milliseconds: (snap['positionMs'] as num?)?.toInt() ?? 0,
    );
    _remoteBaseAt = DateTime.now();
    state = AudioPlayerState(
      currentTrack: read.track,
      queue: read.queue,
      currentIndex: read.index,
      isPlaying: snap['playing'] == true,
      isBuffering: snap['buffering'] == true,
      position: _remoteBase,
      duration: Duration(
        milliseconds: (snap['durationMs'] as num?)?.toInt() ?? 0,
      ),
      volume: ((snap['volume'] as num?) ?? state.volume).toDouble().clamp(
        0.0,
        1.0,
      ),
      speed: state.speed,
      isShuffle: snap['shuffle'] == true,
      repeatMode:
          PlaybackRepeatMode.values.asNameMap()[snap['repeat']] ??
          PlaybackRepeatMode.off,
      autoplay: snap['autoplay'] != false,
      crossfadeSeconds:
          (snap['crossfadeSeconds'] as num?)?.toInt().clamp(0, 12) ??
          state.crossfadeSeconds,
      source: snap['source'] as String?,
      remoteDeviceId: state.remoteDeviceId,
      remoteDeviceName: state.remoteDeviceName,
    );
    if (changed && read.track != null) {
      _ref.read(dynamicThemeProvider.notifier).updateFromTrack(read.track!);
      _ref
          .read(lyricsControllerProvider.notifier)
          .loadLyricsForTrack(read.track!);
    }
  }

  void _setRemotePlaying(bool playing) {
    _remoteBase = state.position;
    _remoteBaseAt = DateTime.now();
    state = state.copyWith(isPlaying: playing);
  }

  /// Stops controlling the other device. With [continueHere] the music
  /// carries on on this device from where it was; otherwise the song waits
  /// here, paused.
  Future<void> detachRemote({bool continueHere = false}) async {
    if (_remoteSend == null) return;
    _remoteSend = null;
    _remoteTicker?.cancel();
    _remoteTicker = null;
    final wasPlaying = state.isPlaying;
    state = state.copyWith(
      clearRemote: true,
      isPlaying: false,
      isBuffering: false,
    );
    final track = state.currentTrack;
    if (track == null) return;
    if (continueHere && wasPlaying) {
      await playTrack(
        track,
        newQueue: state.queue,
        startAt: state.position,
        source: state.source,
      );
    } else {
      _pendingRestore = state.position;
      _saveNow();
    }
  }

  /// Takes over playback sent from another device ("play on this device").
  Future<void> takeOver(Map<String, dynamic> snap) async {
    if (_remoteSend != null) await detachRemote();
    final read = _readSnapshot(snap);
    final track = read.track;
    if (track == null) return;
    state = state.copyWith(
      isShuffle: snap['shuffle'] == true,
      repeatMode:
          PlaybackRepeatMode.values.asNameMap()[snap['repeat']] ??
          state.repeatMode,
    );
    final position = Duration(
      milliseconds: (snap['positionMs'] as num?)?.toInt() ?? 0,
    );
    final source = snap['source'] as String?;
    if (snap['playing'] == true) {
      await playTrack(
        track,
        newQueue: read.queue,
        startAt: position,
        source: source,
      );
    } else {
      ++_playRequest;
      await _player.stop();
      _pendingRestore = position;
      state = state.copyWith(
        currentTrack: track,
        queue: read.queue,
        currentIndex: read.index,
        position: position,
        duration: track.duration,
        isPlaying: false,
        isBuffering: false,
        source: source,
        clearSource: source == null,
      );
      _ref.read(dynamicThemeProvider.notifier).updateFromTrack(track);
      _ref.read(lyricsControllerProvider.notifier).loadLyricsForTrack(track);
      _saveNow();
    }
  }

  /// Runs a command sent by a device controlling this one.
  Future<void> handleRemoteCommand(Map<String, dynamic> cmd) async {
    if (_remoteSend != null) return; // this device isn't the one playing
    switch (cmd['action']) {
      case 'play':
        await play();
      case 'pause':
        await pause();
      case 'toggle':
        await togglePlayPause();
      case 'seek':
        await seek(
          Duration(milliseconds: (cmd['positionMs'] as num?)?.toInt() ?? 0),
        );
      case 'next':
        await next();
      case 'previous':
        await previous();
      case 'volume':
        await setVolume(((cmd['volume'] as num?) ?? state.volume).toDouble());
      case 'shuffle':
        setShuffle(cmd['on'] == true);
      case 'repeat':
        setRepeatMode(
          PlaybackRepeatMode.values.asNameMap()[cmd['mode']] ??
              PlaybackRepeatMode.off,
        );
      case 'autoplay':
        setAutoplay(cmd['on'] != false);
      case 'crossfade':
        setCrossfadeSeconds((cmd['seconds'] as num?)?.toInt() ?? 0);
      case 'playTrack':
        final track = _trackFromJson(cmd['track']);
        if (track == null) return;
        await playTrack(
          track,
          newQueue: cmd.containsKey('queue')
              ? _tracksFromJson(cmd['queue'])
              : null,
          source: cmd['source'] as String?,
          startAt: Duration(
            milliseconds: (cmd['positionMs'] as num?)?.toInt() ?? 0,
          ),
        );
      case 'queueAdd':
        addAllToQueue(_tracksFromJson(cmd['tracks']));
      case 'queueNext':
        insertAllNext(_tracksFromJson(cmd['tracks']));
      case 'queueRemove':
        removeFromQueue((cmd['index'] as num?)?.toInt() ?? -1);
      case 'queueReorder':
        reorderQueue(
          (cmd['from'] as num?)?.toInt() ?? -1,
          (cmd['to'] as num?)?.toInt() ?? -1,
        );
      case 'queueClear':
        clearQueue();
    }
  }

  @override
  void dispose() {
    _upcomingTimer?.cancel();
    _errorCheck?.cancel();
    _sleepTimer?.cancel();
    _filterDebounce?.cancel();
    _remoteTicker?.cancel();
    _saveTimer?.cancel();
    _saveSession();
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _player.dispose();
    super.dispose();
  }
}

/// Finds a downloaded copy of a song (the Windows app's downloads); none by
/// default.
final downloadedCopyProvider = Provider<MusicTrack? Function(MusicTrack)>(
  (ref) =>
      (_) => null,
);

final audioPlayerProvider =
    StateNotifierProvider<AudioPlayerController, AudioPlayerState>((ref) {
      return AudioPlayerController(ref);
    });
