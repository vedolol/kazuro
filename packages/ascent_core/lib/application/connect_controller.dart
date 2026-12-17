import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/platform/device_info.dart';
import 'audio_player_controller.dart';
import 'listen_along_controller.dart';
import 'sync_controller.dart';

@immutable
class ConnectState {
  final List<ConnectDevice> devices;
  final Map<String, Map<String, dynamic>> playback;

  const ConnectState({this.devices = const [], this.playback = const {}});

  bool isPlaying(String deviceId) => playback[deviceId]?['playing'] == true;

  ConnectState copyWith({
    List<ConnectDevice>? devices,
    Map<String, Map<String, dynamic>>? playback,
  }) => ConnectState(
    devices: devices ?? this.devices,
    playback: playback ?? this.playback,
  );
}

class ConnectController extends StateNotifier<ConnectState> {
  final Ref _ref;
  StreamSubscription<({String from, Map<String, dynamic> msg})>? _relaySub;
  Timer? _heartbeat;
  Timer? _sendSoon;
  AudioPlayerState? _lastSent;
  DateTime _lastSentAt = DateTime.fromMillisecondsSinceEpoch(0);
  double? _phoneVolume;
  String? _leftDevice;

  ConnectController(this._ref) : super(const ConnectState()) {
    final sync = _ref.read(syncControllerProvider.notifier);
    _relaySub = sync.relays.listen(_onRelay);
    _ref.listen<List<ConnectDevice>>(
      syncControllerProvider.select((s) => s.devices),
      (previous, devices) => _onDevices(previous ?? const [], devices),
      fireImmediately: true,
    );
    _ref.listen<AudioPlayerState>(
      audioPlayerProvider,
      (_, player) => _onPlayerChanged(player),
    );
    _heartbeat = Timer.periodic(const Duration(seconds: 15), (_) {
      final player = _ref.read(audioPlayerProvider);
      if (player.isPlaying && !player.isRemote) _broadcastState();
    });
    if (Platform.isAndroid) {
      DeviceInfo.mediaVolume().then((v) => _phoneVolume = v);
      DeviceInfo.listenMediaVolume((v) {
        _phoneVolume = v;
        final player = _ref.read(audioPlayerProvider);
        if (player.isRemote) {
          // While the phone controls another device, its hardware volume
          // buttons control that device too.
          _player.setVolume(v);
        } else {
          _broadcastSoon();
        }
      });
    }
  }

  SyncController get _sync => _ref.read(syncControllerProvider.notifier);
  AudioPlayerController get _player => _ref.read(audioPlayerProvider.notifier);

  ConnectDevice? _device(String id) =>
      state.devices.where((d) => d.id == id).firstOrNull;

  void _onDevices(List<ConnectDevice> previous, List<ConnectDevice> devices) {
    final ids = {for (final d in devices) d.id};
    state = state.copyWith(
      devices: devices,
      playback: {
        for (final e in state.playback.entries)
          if (ids.contains(e.key)) e.key: e.value,
      },
    );
    final player = _ref.read(audioPlayerProvider);
    if (player.isRemote && !ids.contains(player.remoteDeviceId)) {
      _player.detachRemote();
      _player.showNotice(
        '${player.remoteDeviceName ?? 'The other device'} disconnected',
      );
    }
    final newcomers = devices.where((d) => !previous.any((p) => p.id == d.id));
    if (newcomers.isNotEmpty) {
      if (!player.isRemote && player.hasTrack) _broadcastState();
      _sync.relay({'kind': 'hello'});
    }
  }

  Future<void> _onRelay(({String from, Map<String, dynamic> msg}) relay) async {
    final from = relay.from;
    final msg = relay.msg;
    final player = _ref.read(audioPlayerProvider);
    switch (msg['kind']) {
      case 'state':
        final snap = msg['state'];
        if (snap is! Map<String, dynamic>) return;
        final previous = state.playback[from];
        state = state.copyWith(playback: {...state.playback, from: snap});
        if (player.remoteDeviceId == from) {
          _player.applyRemoteState(snap);
        } else if (_shouldFollow(from, snap, previous, player)) {
          _attach(from, snap);
        }
      case 'cmd':
        if (player.isRemote) return;
        if (msg['action'] == 'volume' && Platform.isAndroid) {
          final volume = (msg['volume'] as num?)?.toDouble();
          if (volume != null) {
            _phoneVolume = volume;
            await DeviceInfo.setMediaVolume(volume);
            _broadcastSoon();
          }
          return;
        }
        await _player.handleRemoteCommand(msg);
      case 'transfer':
        final snap = msg['state'];
        if (snap is! Map<String, dynamic>) return;
        _leftDevice = null;
        await _player.takeOver(snap);
        _broadcastState();
      case 'hello':
        if (!player.isRemote && player.hasTrack) _broadcastState(to: from);
    }
  }

  bool _shouldFollow(
    String from,
    Map<String, dynamic> snap,
    Map<String, dynamic>? previous,
    AudioPlayerState player,
  ) {
    // Listen along already decides what this device plays
    if (_ref.read(listenAlongProvider).isActive) return false;
    if (player.isRemote || player.isPlaying || player.isBuffering) return false;
    if (snap['playing'] != true || snap['track'] == null) return false;
    if (_leftDevice == from) {
      if ((previous?['track'] as Map?)?['id'] ==
          (snap['track'] as Map?)?['id']) {
        return false;
      }
      _leftDevice = null;
    }
    return true;
  }

  void _attach(String deviceId, Map<String, dynamic>? snap) {
    final device = _device(deviceId);
    if (device == null) return;
    _player.attachRemote(
      id: deviceId,
      name: device.name,
      send: (command) => _sync.relay({'kind': 'cmd', ...command}, to: deviceId),
      snapshot: snap,
    );
  }

  void _onPlayerChanged(AudioPlayerState player) {
    if (_ref.read(listenAlongProvider).role == ListenRole.guest) return;
    if (player.isRemote || state.devices.isEmpty) return;
    final last = _lastSent;
    if (last == null) {
      _broadcastSoon();
      return;
    }
    final expected = last.isPlaying
        ? last.position + DateTime.now().difference(_lastSentAt)
        : last.position;
    final changed =
        player.currentTrack?.id != last.currentTrack?.id ||
        player.isPlaying != last.isPlaying ||
        player.isBuffering != last.isBuffering ||
        player.duration != last.duration ||
        player.volume != last.volume ||
        player.isShuffle != last.isShuffle ||
        player.repeatMode != last.repeatMode ||
        player.autoplay != last.autoplay ||
        player.crossfadeSeconds != last.crossfadeSeconds ||
        player.source != last.source ||
        player.currentIndex != last.currentIndex ||
        !listEquals(
          player.queue.map((t) => t.id).toList(),
          last.queue.map((t) => t.id).toList(),
        ) ||
        (player.position - expected).abs() > const Duration(seconds: 3);
    if (changed) _broadcastSoon();
  }

  void _broadcastSoon() {
    _sendSoon ??= Timer(const Duration(milliseconds: 250), () {
      _sendSoon = null;
      _broadcastState();
    });
  }

  void _broadcastState({String? to}) {
    final player = _ref.read(audioPlayerProvider);
    if (_ref.read(listenAlongProvider).role == ListenRole.guest) return;
    if (player.isRemote || state.devices.isEmpty) return;
    _lastSent = player;
    _lastSentAt = DateTime.now();
    _sync.relay({'kind': 'state', 'state': _snapshot()}, to: to);
  }

  Map<String, Object?> _snapshot() {
    final snap = _player.snapshot();
    if (Platform.isAndroid && _phoneVolume != null) {
      snap['volume'] = _phoneVolume;
    }
    return snap;
  }

  Future<void> playOn(String? deviceId) async {
    final player = _ref.read(audioPlayerProvider);
    if (deviceId == null) {
      if (!player.isRemote) return;
      final from = player.remoteDeviceId!;
      _leftDevice = from;
      _sync.relay({'kind': 'cmd', 'action': 'pause'}, to: from);
      await _player.detachRemote(continueHere: true);
      _broadcastState();
      return;
    }
    if (player.remoteDeviceId == deviceId) return;
    final playing = player.isPlaying || player.isBuffering;
    if (player.isRemote) {
      _sync.relay({
        'kind': 'cmd',
        'action': 'pause',
      }, to: player.remoteDeviceId);
    }
    if (player.hasTrack) {
      final snap = _snapshot()..['playing'] = playing;
      _sync.relay({'kind': 'transfer', 'state': snap}, to: deviceId);
      _attach(deviceId, Map<String, dynamic>.from(snap));
    } else {
      _attach(deviceId, state.playback[deviceId]);
    }
  }

  @override
  void dispose() {
    _relaySub?.cancel();
    _heartbeat?.cancel();
    _sendSoon?.cancel();
    super.dispose();
  }
}

final connectControllerProvider =
    StateNotifierProvider<ConnectController, ConnectState>(
      (ref) => ConnectController(ref),
    );
