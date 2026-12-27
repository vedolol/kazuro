import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/application/artist_credits.dart';

import 'home_widget.dart';

/// Mirrors the player into Android's media session: the playback
/// notification, lock screen, headset buttons and Bluetooth controls. While
/// something plays, audio_service also runs a foreground service so Android
/// doesn't stop the music in the background.
class AscentAudioHandler extends BaseAudioHandler with SeekHandler {
  final ProviderContainer _container;

  // Last position reported to the session; Android extrapolates from it, so
  // only jumps (seeks, track changes) need to be sent.
  Duration _reportedPosition = Duration.zero;
  DateTime _reportedAt = DateTime.now();

  /// Set when the app was swiped away from the recent apps: the session
  /// stays quiet (no notification) until something plays again.
  bool _closed = false;

  String? _widgetTitle;
  String? _widgetArtist;
  String? _widgetArt;
  bool? _widgetPlaying;

  void _syncHomeWidget(AudioPlayerState state, String? artist, String? artUrl) {
    final track = state.currentTrack;
    if (track == null) {
      if (_widgetTitle != null) {
        _widgetTitle = null;
        _widgetArtist = null;
        _widgetArt = null;
        _widgetPlaying = null;
        HomeWidgetBridge.clear();
      }
      return;
    }
    if (_widgetTitle == track.title &&
        _widgetArtist == artist &&
        _widgetArt == artUrl &&
        _widgetPlaying == state.isPlaying) {
      return;
    }
    _widgetTitle = track.title;
    _widgetArtist = artist;
    _widgetArt = artUrl;
    _widgetPlaying = state.isPlaying;
    HomeWidgetBridge.update(
      title: track.title,
      artist: artist ?? track.artist,
      playing: state.isPlaying,
      artUrl: artUrl,
    );
  }

  AscentAudioHandler(this._container) {
    _container.listen<AudioPlayerState>(
      audioPlayerProvider,
      (previous, next) => _sync(previous, next),
      fireImmediately: true,
    );
    // All of a song's artists arrive a moment after it starts
    _container.listen(artistCreditsProvider, (_, _) {
      final state = _container.read(audioPlayerProvider);
      _sync(state, state);
    });
  }

  AudioPlayerController get _player =>
      _container.read(audioPlayerProvider.notifier);

  void _sync(AudioPlayerState? previous, AudioPlayerState state) {
    if (_closed) {
      if (!state.isPlaying) return;
      _closed = false;
    }
    final track = state.currentTrack;
    final current = mediaItem.value;
    if (track != null) {
      _container.read(artistCreditsProvider.notifier).request(track);
    }
    final artists = track == null
        ? null
        : artistNamesOf(track, _container.read(artistCreditsProvider));
    _syncHomeWidget(state, artists, track?.artUrl);
    if (track != null) {
      final album = track.album.isEmpty ? null : track.album;
      final artUri = _mediaArtUri(track.artUrl);
      if (current?.id != track.id ||
          current?.title != track.title ||
          current?.artist != artists ||
          current?.album != album ||
          current?.artUri != artUri ||
          (state.duration > Duration.zero &&
              current?.duration != state.duration)) {
        mediaItem.add(
          MediaItem(
            id: track.id,
            title: track.title,
            artist: artists,
            album: album,
            artUri: artUri,
            duration: state.duration > Duration.zero ? state.duration : null,
          ),
        );
      }
    }

    final processing = track == null
        ? AudioProcessingState.idle
        : (state.isBuffering
              ? AudioProcessingState.loading
              : AudioProcessingState.ready);
    final old = playbackState.value;

    final elapsed = old.playing
        ? DateTime.now().difference(_reportedAt) * old.speed
        : Duration.zero;
    final drift = (state.position - (_reportedPosition + elapsed)).abs();
    final changed =
        old.playing != state.isPlaying ||
        old.processingState != processing ||
        old.speed != state.speed ||
        previous?.currentTrack?.id != track?.id ||
        drift > const Duration(seconds: 2);
    if (!changed) return;

    _reportedPosition = state.position;
    _reportedAt = DateTime.now();
    playbackState.add(
      old.copyWith(
        controls: [
          MediaControl.skipToPrevious,
          state.isPlaying ? MediaControl.pause : MediaControl.play,
          MediaControl.skipToNext,
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
        },
        androidCompactActionIndices: const [0, 1, 2],
        processingState: processing,
        playing: state.isPlaying,
        updatePosition: state.position,
        bufferedPosition: state.buffered,
        speed: state.speed,
      ),
    );
  }

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> skipToNext() => _player.next();

  @override
  Future<void> skipToPrevious() => _player.previous();

  @override
  Future<void> stop() async {
    await _player.pause();
    await super.stop();
  }

  /// The app was swiped away from the recent apps: closing it stops the
  /// music (going home or to another app doesn't). When the phone is only
  /// controlling another device, that one keeps playing.
  @override
  Future<void> onTaskRemoved() async {
    _closed = true;
    if (!_container.read(audioPlayerProvider).isRemote) {
      await _player.pause();
    }
    await super.stop();
  }
}

Uri? _mediaArtUri(String? artUrl) {
  if (artUrl == null) return null;
  final trimmed = artUrl.trim();
  if (trimmed.isEmpty) return null;
  final uri = Uri.tryParse(trimmed);
  if (uri != null &&
      (uri.scheme == 'http' ||
          uri.scheme == 'https' ||
          uri.scheme == 'file' ||
          uri.scheme == 'content')) {
    return uri;
  }
  return Uri.file(trimmed);
}
