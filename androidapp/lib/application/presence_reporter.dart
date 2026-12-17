import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/application/sync_controller.dart';

/// Tells linked devices what the phone is playing, so a linked PC can show
/// it on Discord (phones can't set a Discord status themselves).
///
/// Sends only when something visible changes: the song, play/pause, or a
/// jump in position (seeking), not on every progress tick.
class PresenceReporter {
  final Ref _ref;
  String? _lastTrackId;
  bool? _lastPlaying;
  Duration _lastPosition = Duration.zero;
  DateTime _lastSentAt = DateTime.fromMillisecondsSinceEpoch(0);

  PresenceReporter(this._ref) {
    _ref.listen<AudioPlayerState>(
      audioPlayerProvider,
      (_, player) => _maybeSend(player),
    );
    _ref.listen<SyncStatus>(syncControllerProvider.select((s) => s.status), (
      _,
      status,
    ) {
      if (status == SyncStatus.connected) _send(_ref.read(audioPlayerProvider));
    });
  }

  void _maybeSend(AudioPlayerState player) {
    final trackChanged = player.currentTrack?.id != _lastTrackId;
    final playingChanged = player.isPlaying != _lastPlaying;
    // Where the song should be if it simply kept playing
    final expected = _lastPlaying == true
        ? _lastPosition + DateTime.now().difference(_lastSentAt)
        : _lastPosition;
    final jumped =
        (player.position - expected).abs() > const Duration(seconds: 4);
    // Wait for the real length before announcing a new song
    if (trackChanged &&
        player.duration == Duration.zero &&
        player.currentTrack != null)
      return;
    if (trackChanged || playingChanged || jumped) _send(player);
  }

  void _send(AudioPlayerState player) {
    _lastTrackId = player.currentTrack?.id;
    _lastPlaying = player.isPlaying;
    _lastPosition = player.position;
    _lastSentAt = DateTime.now();
    final sync = _ref.read(syncControllerProvider.notifier);
    sync.sendPresence(
      device: 'phone',
      track: player.currentTrack,
      position: player.position,
      duration: player.duration,
      playing: player.isPlaying,
    );
  }
}

final presenceReporterProvider = Provider<PresenceReporter>(
  (ref) => PresenceReporter(ref),
);
