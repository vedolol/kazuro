import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../core/constants/app_constants.dart';
import '../core/platform/device_info.dart';
import '../domain/models/music_track.dart';
import 'audio_player_controller.dart';

enum ListenRole { none, host, guest }

/// Someone in a listen along (besides the host, who is the room's owner).
@immutable
class ListenGuest {
  final String id;
  final String name;
  final String platform;
  final DateTime joinedAt;

  const ListenGuest({
    required this.id,
    required this.name,
    required this.platform,
    required this.joinedAt,
  });

  bool get isPhone => platform == 'android';

  @override
  bool operator ==(Object other) =>
      other is ListenGuest &&
      other.id == id &&
      other.name == name &&
      other.platform == platform;

  @override
  int get hashCode => Object.hash(id, name, platform);
}

@immutable
class ListenState {
  final ListenRole role;
  final String? code;
  final String? roomId;

  /// This device's id in the room while a guest (the server's welcome).
  final String? guestId;

  /// The name this device shows as, remembered between rooms.
  final String username;
  final String hostName;
  final List<ListenGuest> guests;
  final bool connected;
  final bool hostAway;

  /// The guest paused on their own; "jump to live" resumes following.
  final bool pausedLocally;

  /// What the host is doing, for the guest's status line.
  final bool hostPlaying;
  final bool hostBuffering;

  /// How far behind the live position this guest is.
  final Duration behindBy;
  final DateTime? startedAt;
  final String? error;

  const ListenState({
    this.role = ListenRole.none,
    this.code,
    this.roomId,
    this.guestId,
    this.username = '',
    this.hostName = 'Someone',
    this.guests = const [],
    this.connected = false,
    this.hostAway = false,
    this.pausedLocally = false,
    this.hostPlaying = false,
    this.hostBuffering = false,
    this.behindBy = Duration.zero,
    this.startedAt,
    this.error,
  });

  bool get isActive => role != ListenRole.none;
  bool get isHost => role == ListenRole.host;
  bool get isGuest => role == ListenRole.guest;

  /// The host plus everyone who joined.
  int get listenerCount => guests.length + 1;

  /// "123 456", easier to read out.
  String get codeLabel {
    final value = code ?? '';
    return value.length == 6
        ? '${value.substring(0, 3)} ${value.substring(3)}'
        : value;
  }

  ListenState copyWith({
    ListenRole? role,
    String? code,
    String? roomId,
    String? guestId,
    String? username,
    String? hostName,
    List<ListenGuest>? guests,
    bool? connected,
    bool? hostAway,
    bool? pausedLocally,
    bool? hostPlaying,
    bool? hostBuffering,
    Duration? behindBy,
    DateTime? startedAt,
    String? error,
    bool clearError = false,
  }) {
    return ListenState(
      role: role ?? this.role,
      code: code ?? this.code,
      roomId: roomId ?? this.roomId,
      guestId: guestId ?? this.guestId,
      username: username ?? this.username,
      hostName: hostName ?? this.hostName,
      guests: guests ?? this.guests,
      connected: connected ?? this.connected,
      hostAway: hostAway ?? this.hostAway,
      pausedLocally: pausedLocally ?? this.pausedLocally,
      hostPlaying: hostPlaying ?? this.hostPlaying,
      hostBuffering: hostBuffering ?? this.hostBuffering,
      behindBy: behindBy ?? this.behindBy,
      startedAt: startedAt ?? this.startedAt,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

/// The song and queue a guest had before joining, to give back on leaving.
class _StashedSession {
  final MusicTrack? track;
  final List<MusicTrack> queue;
  final int index;
  final Duration position;
  final String? source;
  final double speed;
  final bool wasPlaying;

  const _StashedSession({
    required this.track,
    required this.queue,
    required this.index,
    required this.position,
    required this.source,
    required this.speed,
    required this.wasPlaying,
  });
}

/// One host and their guests play the same queue, each device streaming
/// locally. The host sends its player state (track, queue, position, playing)
/// about once a second; guests line their own player up with the live
/// position, using the server's timestamps so a slow connection only shifts
/// the target, not the sync.
///
/// Rooms live on the link worker (link-worker/src/listen.js) and hold only
/// playback state, never the library.
class ListenAlongController extends StateNotifier<ListenState> {
  final Ref _ref;
  final Dio _http = Dio(
    BaseOptions(
      baseUrl: AppConstants.syncBaseUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
    ),
  );

  static const _prefDeviceId = 'ascent_listen_device_id';
  static const _prefUsername = 'ascent_listen_username';
  static const _maxNameLength = 30;
  static const _heartbeat = Duration(seconds: 1);
  static const _guestTick = Duration(milliseconds: 250);
  static const _pingEvery = Duration(seconds: 5);

  WebSocket? _socket;
  Timer? _connectTimer;
  Timer? _hostHeartbeat;
  Timer? _hostSendSoon;
  Timer? _guestTicker;
  Timer? _pingTimer;
  String? _token;
  String? _roomId;
  String _pendingReason = 'tick';
  int _connectGeneration = 0;
  int _failedConnects = 0;
  Duration _retryDelay = const Duration(seconds: 1);
  bool _closing = false;
  String? _deviceId;
  String? _savedUsername;
  Future<void>? _usernameLoad;

  /// Latest state from the host (guest only) and when the server relayed it.
  Map<String, dynamic>? _hostState;
  int _hostStateServerAt = 0;
  DateTime _hostStateReceivedAt = DateTime.now();

  /// Guest: what is loaded here, and whether the user paused locally.
  String? _loadedTrackId;
  bool _loadedUnplayable = false;
  bool _manualPause = false;
  bool _applyingState = false;
  (Map<String, dynamic>, int)? _queuedState;
  int _lastAppliedServerAt = 0;

  /// Host: the last state sent, to spot seeks and queue edits.
  Duration _sentPosition = Duration.zero;
  DateTime _sentAt = DateTime.now();
  bool _sentPlaying = false;
  double _sentSpeed = 1.0;

  /// Server clock minus local clock, and the best round trip seen.
  Duration _clockOffset = Duration.zero;
  Duration? _bestRtt;

  _StashedSession? _stash;

  ListenAlongController(this._ref) : super(const ListenState()) {
    _ref.listen<AudioPlayerState>(audioPlayerProvider, _onPlayerChanged);
    _usernameLoad = _loadUsername();
  }

  AudioPlayerController get _player => _ref.read(audioPlayerProvider.notifier);
  AudioPlayerState get _playerState => _ref.read(audioPlayerProvider);

  // ---------------------------------------------------------------------------
  // Hosting

  /// Starts hosting the current playback. Returns the room code, or null and
  /// sets [ListenState.error]. [username] is the name friends see; when it is
  /// empty, the last name used is kept, then the device name.
  Future<String?> host({String? username}) async {
    if (state.isHost && state.code != null) return state.code;
    if (state.isActive) await leave(quiet: true);
    state = state.copyWith(clearError: true);
    _stash = null;
    if (_playerState.currentTrack == null) {
      _fail('Play a song first, then start a listen along');
      return null;
    }

    try {
      if (_playerState.isRemote) await _player.detachRemote();
      final me = await DeviceInfo.local();
      final name = await _resolveName(username, me.name);
      final id = await _localDeviceId();
      final response = await _http.post<Map<String, dynamic>>(
        '/listen/rooms',
        data: {
          'host': {'id': id, 'name': name, 'platform': me.platform},
          'state': _player.listenSnapshot(reason: 'start'),
        },
      );
      final data = response.data;
      final code = data?['code'] as String?;
      final roomId = data?['roomId'] as String?;
      final token = data?['hostToken'] as String?;
      if (code == null || roomId == null || token == null) {
        _fail("Couldn't start a listen along");
        return null;
      }
      _token = token;
      _roomId = roomId;
      _failedConnects = 0;
      _retryDelay = const Duration(seconds: 1);
      state = ListenState(
        role: ListenRole.host,
        code: code,
        roomId: roomId,
        username: name,
        hostName: name,
        startedAt: DateTime.now(),
      );
      final connected = await _connectSocket();
      if (connected) {
        _startHostHeartbeat();
        _sendHostState('start');
      } else {
        _scheduleReconnect();
      }
      return code;
    } on DioException catch (e) {
      _fail(_messageFor(e));
      return null;
    } catch (e) {
      debugPrint('[ListenAlong] host failed: $e');
      _fail("Couldn't start a listen along");
      return null;
    }
  }

  /// Ends the room for everyone. The host keeps playing their own music.
  Future<void> endHosting({bool quiet = false}) async {
    if (!state.isHost) return;
    _closing = true;
    if (_socket != null) {
      _send({'type': 'end'});
      // Let the message go out before the socket closes
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
    await _closeSocket();
    _cleanupTimers();
    _token = null;
    _roomId = null;
    state = _idleState();
    _closing = false;
    if (!quiet) _player.showNotice('Listen along ended');
  }

  void kick(String guestId) {
    if (!state.isHost) return;
    _send({'type': 'kick', 'guestId': guestId});
  }

  // ---------------------------------------------------------------------------
  // Joining

  /// Joins the room [rawCode] points at. Returns false (and sets the error,
  /// and a notice unless [quiet]) when the code is wrong or expired.
  /// [username] is the name shown to the room; when it is empty, the last name
  /// used is kept, then the device name.
  Future<bool> join(
    String rawCode, {
    String? username,
    bool quiet = false,
  }) async {
    final code = rawCode.replaceAll(RegExp(r'\D'), '');
    state = state.copyWith(clearError: true);
    if (code.length != 6) {
      _fail('Enter the 6-digit code', quiet: quiet);
      return false;
    }
    if (state.isActive) await leave(quiet: true);
    await _stashLocalSession();

    try {
      final me = await DeviceInfo.local();
      final name = await _resolveName(username, me.name);
      final response = await _http.post<Map<String, dynamic>>(
        '/listen/rooms/$code/join',
        data: {
          'guest': {'name': name, 'platform': me.platform},
        },
      );
      final data = response.data;
      final token = data?['guestToken'] as String?;
      final roomId = data?['roomId'] as String?;
      if (token == null || roomId == null) {
        _stash = null;
        _fail('Wrong or expired code', quiet: quiet);
        return false;
      }
      _token = token;
      _roomId = roomId;
      _failedConnects = 0;
      _retryDelay = const Duration(seconds: 1);
      _clockOffset = Duration.zero;
      _bestRtt = null;
      _loadedTrackId = null;
      _loadedUnplayable = false;
      _manualPause = false;
      _hostState = null;
      _hostStateServerAt = 0;
      _lastAppliedServerAt = 0;
      final host = data?['host'];
      state = ListenState(
        role: ListenRole.guest,
        code: code,
        roomId: roomId,
        guestId: data?['guestId'] as String?,
        username: name,
        hostName: host is Map
            ? (host['name'] as String? ?? 'Someone')
            : 'Someone',
        guests: _guestsFrom(data?['guests']),
        hostAway: data?['hostAway'] == true,
        startedAt: _dateFrom(data?['startedAt']),
        hostPlaying: false,
      );
      _player.beginListenGuest(
        onToggle: () => unawaited(toggleGuestPause()),
        onPlay: () => unawaited(jumpToLive()),
        onPause: () => unawaited(pauseGuest()),
        onLeft: _userPickedSong,
      );
      // Don't keep playing our own song while the room connects
      await _player.listenPause();
      final connected = await _connectSocket();
      if (!connected) _scheduleReconnect();
      return true;
    } on DioException catch (e) {
      await _abortJoin(_messageFor(e), quiet: quiet);
      return false;
    } catch (e) {
      debugPrint('[ListenAlong] join failed: $e');
      await _abortJoin("Couldn't join the listen along", quiet: quiet);
      return false;
    }
  }

  Future<void> _abortJoin(String message, {required bool quiet}) async {
    final stash = _stash;
    _stash = null;
    _player.endListenGuest();
    state = _idleState();
    if (stash != null) {
      await _player.restoreLocalSession(
        track: stash.track,
        queue: stash.queue,
        index: stash.index,
        position: stash.position,
        source: stash.source,
      );
      await _player.listenSetSpeed(stash.speed);
    }
    _fail(message, quiet: quiet);
  }

  Future<void> _stashLocalSession() async {
    if (_stash != null) return;
    if (_playerState.isRemote) await _player.detachRemote();
    final snap = _player.snapshot();
    final read = _readSnapshot(snap);
    _stash = _StashedSession(
      track: read.track,
      queue: read.queue,
      index: read.index,
      position: Duration(
        milliseconds: (snap['positionMs'] as num?)?.toInt() ?? 0,
      ),
      source: snap['source'] as String?,
      speed: _playerState.speed,
      wasPlaying: _playerState.isPlaying,
    );
  }

  /// Leaves the room. A guest gets their own queue and position back,
  /// paused where they left it; the host's music simply keeps playing.
  Future<void> leave({bool restore = true, bool quiet = false}) async {
    if (state.isHost) return endHosting(quiet: quiet);
    if (!state.isGuest) return;

    _closing = true;
    _send({'type': 'leave'});
    await _closeSocket();
    _cleanupTimers();
    _token = null;
    _roomId = null;
    final stash = _stash;
    _stash = null;
    _loadedTrackId = null;
    _loadedUnplayable = false;
    _manualPause = false;
    _hostState = null;
    state = _idleState();
    _player.endListenGuest();
    if (restore && stash != null) {
      await _player.restoreLocalSession(
        track: stash.track,
        queue: stash.queue,
        index: stash.index,
        position: stash.position,
        source: stash.source,
      );
    }
    if (stash != null) await _player.listenSetSpeed(stash.speed);
    _closing = false;
    if (!quiet) _player.showNotice('Left the listen along');
  }

  /// The guest picked another song: drop the room without restoring the
  /// stashed one, since they are playing something new now.
  void _userPickedSong() {
    if (!state.isGuest) return;
    final ownSpeed = _stash?.speed;
    if (ownSpeed != null) unawaited(_player.listenSetSpeed(ownSpeed));
    unawaited(_leaveForNewSong());
  }

  Future<void> _leaveForNewSong() async {
    _closing = true;
    _send({'type': 'leave'});
    await _closeSocket();
    _cleanupTimers();
    _token = null;
    _roomId = null;
    _stash = null;
    _loadedTrackId = null;
    _loadedUnplayable = false;
    _manualPause = false;
    _hostState = null;
    state = _idleState();
    _closing = false;
  }

  // ---------------------------------------------------------------------------
  // Guest playback

  /// Pause just this device; the host and other guests carry on.
  Future<void> pauseGuest() async {
    if (!state.isGuest) return;
    _manualPause = true;
    state = state.copyWith(pausedLocally: true);
    await _player.listenPause();
  }

  /// The guest's play/pause button: pause locally, or catch up to live.
  Future<void> toggleGuestPause() async {
    if (!state.isGuest) return;
    if (_manualPause) {
      await jumpToLive();
    } else {
      await pauseGuest();
    }
  }

  /// Back to where the host is right now.
  Future<void> jumpToLive() async {
    if (!state.isGuest) return;
    _manualPause = false;
    state = state.copyWith(pausedLocally: false, behindBy: Duration.zero);
    final snap = _hostState;
    if (snap == null) return;
    final track = _trackFromJson(snap['track']);
    if (track == null) {
      await _player.listenPause();
      return;
    }
    if (_loadedTrackId != track.id || _loadedUnplayable) {
      await _applyHostState(snap, _hostStateServerAt, force: true);
      return;
    }
    await _player.listenSetSpeed(_speedOf(snap));
    final target = _targetPosition(snap);
    await _player.listenSeek(target);
    if (snap['playing'] == true && snap['buffering'] != true) {
      await _player.listenPlay();
    } else {
      await _player.listenPause();
    }
  }

  void _onPlayerChanged(AudioPlayerState? previous, AudioPlayerState next) {
    if (!state.isActive) return;
    if (state.isHost) {
      if (next.isRemote) {
        unawaited(endHosting(quiet: true));
        return;
      }
      if (_socket == null || previous == null) return;
      final trackChanged = previous.currentTrack?.id != next.currentTrack?.id;
      final playChanged = previous.isPlaying != next.isPlaying;
      final speedChanged = (previous.speed - next.speed).abs() > 0.001;
      final durationChanged = previous.duration != next.duration;
      final queueChanged = !listEquals(
        previous.queue.map((t) => t.id).toList(),
        next.queue.map((t) => t.id).toList(),
      );
      final expected = _sentPlaying
          ? _sentPosition + DateTime.now().difference(_sentAt) * _sentSpeed
          : _sentPosition;
      final seeked =
          next.isPlaying &&
          (next.position - expected).abs() > const Duration(milliseconds: 700);
      if (trackChanged) {
        _sendHostSoon('track');
      } else if (seeked) {
        _sendHostSoon('seek');
      } else if (playChanged) {
        _sendHostSoon(next.isPlaying ? 'play' : 'pause');
      } else if (speedChanged) {
        _sendHostSoon('speed');
      } else if (durationChanged || queueChanged) {
        _sendHostSoon('tick');
      }
      return;
    }
    if (state.isGuest) {
      // Keep the badge honest between heartbeats
      final snap = _hostState;
      if (snap == null) return;
      final target = _targetPosition(snap);
      final drift = target - next.position;
      final behind = drift > const Duration(seconds: 1) ? drift : Duration.zero;
      if (behind != state.behindBy) {
        state = state.copyWith(behindBy: behind);
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Sockets

  Future<bool> _connectSocket() async {
    final token = _token;
    final room = _roomId;
    if (token == null || room == null) return false;
    final generation = ++_connectGeneration;
    try {
      final url =
          '${AppConstants.syncBaseUrl.replaceFirst('http', 'ws')}/listen/ws?room=$room';
      final socket = await WebSocket.connect(
        url,
        headers: {'authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 8));
      if (generation != _connectGeneration || _closing || !state.isActive) {
        socket.close();
        return false;
      }
      _socket = socket..pingInterval = const Duration(seconds: 20);
      socket.listen(
        (raw) => _onMessage(raw, socket),
        onDone: () => _onSocketDone(socket),
        onError: (Object e) {
          debugPrint('[ListenAlong] Socket error: $e');
          _onSocketDone(socket);
        },
        cancelOnError: true,
      );
      return true;
    } catch (e) {
      debugPrint('[ListenAlong] Connect failed: $e');
      return false;
    }
  }

  Future<void> _closeSocket() async {
    ++_connectGeneration;
    final socket = _socket;
    _socket = null;
    if (socket == null) return;
    try {
      await socket.close();
    } catch (_) {}
  }

  void _onSocketDone(WebSocket socket) {
    if (_closing || !identical(_socket, socket)) return;
    _socket = null;
    _pingTimer?.cancel();
    _pingTimer = null;
    _hostHeartbeat?.cancel();
    _hostHeartbeat = null;
    if (state.connected) state = state.copyWith(connected: false);
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_closing || !state.isActive || _connectTimer != null) return;
    _connectTimer = Timer(_retryDelay, () async {
      _connectTimer = null;
      if (_closing || !state.isActive) return;
      final connected = await _connectSocket();
      if (connected) return; // welcome resets the backoff
      _failedConnects++;
      if (_failedConnects >= 8) {
        _giveUp();
        return;
      }
      _retryDelay = Duration(seconds: math.min(_retryDelay.inSeconds * 2, 10));
      _scheduleReconnect();
    });
  }

  /// Reconnects now, e.g. when the phone comes back to the foreground.
  void reconnectNow() {
    if (_closing || !state.isActive || _socket != null) return;
    _connectTimer?.cancel();
    _connectTimer = null;
    _retryDelay = const Duration(seconds: 1);
    _failedConnects = 0;
    unawaited(_connectSocket());
  }

  void _giveUp() {
    final wasGuest = state.isGuest;
    final name = state.hostName;
    if (wasGuest) {
      unawaited(leave());
      _player.showNotice('Lost the listen along connection');
    } else {
      unawaited(endHosting(quiet: true));
      _player.showNotice('Lost the listen along connection');
      debugPrint('[ListenAlong] Gave up reconnecting to $name');
    }
  }

  void _onMessage(Object? raw, WebSocket socket) {
    if (!identical(_socket, socket)) return;
    if (raw is! String || raw.length > 512 * 1024) return;
    Map<String, dynamic> msg;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      msg = Map<String, dynamic>.from(decoded);
    } catch (_) {
      return;
    }
    switch (msg['type']) {
      case 'welcome':
        _onWelcome(msg);
      case 'state':
        final snap = msg['state'];
        if (state.isGuest && snap is Map) {
          unawaited(
            _applyHostState(
              Map<String, dynamic>.from(snap),
              (msg['relayedAt'] as num?)?.toInt() ?? 0,
            ),
          );
        }
      case 'guests':
        state = state.copyWith(guests: _guestsFrom(msg['guests']));
      case 'host-away':
        state = state.copyWith(hostAway: true);
      case 'host-back':
        state = state.copyWith(hostAway: false);
      case 'ended':
        final reason = msg['reason'] as String? ?? '';
        unawaited(_onEnded(reason));
      case 'kicked':
        unawaited(_onKicked());
      case 'pong':
        _onPong(msg);
    }
  }

  void _onWelcome(Map<String, dynamic> msg) {
    final serverNow = (msg['serverNow'] as num?)?.toInt() ?? 0;
    if (serverNow > 0) {
      _clockOffset = Duration(
        milliseconds: serverNow - DateTime.now().millisecondsSinceEpoch,
      );
    }
    _failedConnects = 0;
    _retryDelay = const Duration(seconds: 1);
    final host = msg['host'];
    state = state.copyWith(
      connected: true,
      guestId: msg['guestId'] as String?,
      hostName: host is Map
          ? (host['name'] as String? ?? state.hostName)
          : state.hostName,
      guests: _guestsFrom(msg['guests']),
      hostAway: msg['hostAway'] == true,
      clearError: true,
    );
    if (state.isHost) {
      _startHostHeartbeat();
      _sendHostState('start');
      return;
    }
    _startPing();
    _startGuestTicker();
    final snap = msg['state'];
    if (snap is Map) {
      unawaited(
        _applyHostState(
          Map<String, dynamic>.from(snap),
          (msg['stateAt'] as num?)?.toInt() ?? serverNow,
        ),
      );
    }
  }

  void _onPong(Map<String, dynamic> msg) {
    final sent = (msg['t'] as num?)?.toInt();
    final serverNow = (msg['now'] as num?)?.toInt();
    if (sent == null || serverNow == null) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final rtt = now - sent;
    if (rtt < 0 || rtt > 5000) return;
    final best = _bestRtt;
    if (best == null || rtt <= best.inMilliseconds) {
      final previous = _clockOffset;
      _bestRtt = Duration(milliseconds: rtt);
      _clockOffset = Duration(milliseconds: serverNow - (sent + rtt ~/ 2));
      // The first pong often corrects the rough offset taken from the welcome
      // message; line up again if that moved the target noticeably.
      if (state.isGuest &&
          (_clockOffset - previous).abs() > const Duration(milliseconds: 80)) {
        _correctGuestDrift();
      }
    }
  }

  /// Nudges a playing guest onto the live position after the clock estimate
  /// changed, without touching a pause the guest chose.
  void _correctGuestDrift() {
    if (!state.isGuest || _manualPause || _applyingState) return;
    final snap = _hostState;
    if (snap == null || _loadedTrackId == null || _loadedUnplayable) return;
    if (_playerState.isBuffering) return;
    final target = _targetPosition(snap);
    final drift = target - _player.livePosition;
    if (snap['playing'] == true) {
      if (drift > const Duration(milliseconds: 120) ||
          drift < const Duration(milliseconds: -600)) {
        unawaited(_player.listenSeek(target));
      }
    } else if (drift.abs() > const Duration(milliseconds: 300)) {
      unawaited(_player.listenSeek(target));
    }
  }

  // ---------------------------------------------------------------------------
  // Host heartbeats

  void _startHostHeartbeat() {
    _hostHeartbeat?.cancel();
    _hostHeartbeat = Timer.periodic(_heartbeat, (_) {
      if (state.isHost && _socket != null) _sendHostState('tick');
    });
  }

  void _sendHostSoon(String reason) {
    if (_socket == null || !state.isHost) return;
    if (reason == 'track' || reason == 'seek') {
      _pendingReason = reason;
    } else if (_pendingReason == 'tick') {
      _pendingReason = reason;
    }
    _hostSendSoon ??= Timer(const Duration(milliseconds: 60), () {
      _hostSendSoon = null;
      final value = _pendingReason;
      _pendingReason = 'tick';
      _sendHostState(value);
    });
  }

  void _sendHostState(String reason) {
    if (!state.isHost || _socket == null) return;
    final snap = _player.listenSnapshot(reason: reason);
    _send({
      'type': 'state',
      'state': snap,
      'sentAt': DateTime.now().millisecondsSinceEpoch,
    });
    _sentPosition = Duration(
      milliseconds: (snap['positionMs'] as num?)?.toInt() ?? 0,
    );
    _sentAt = DateTime.now();
    _sentPlaying = snap['playing'] == true;
    _sentSpeed = _speedOf(snap);
  }

  void _send(Map<String, Object?> message) {
    final socket = _socket;
    if (socket == null) return;
    try {
      socket.add(jsonEncode(message));
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // Following the host

  Future<void> _applyHostState(
    Map<String, dynamic> snap,
    int serverAt, {
    bool force = false,
  }) async {
    if (!state.isGuest) return;
    if (serverAt > 0) _hostStateServerAt = serverAt;
    _hostState = snap;
    _hostStateReceivedAt = DateTime.now();
    if (_applyingState) {
      _queuedState = (snap, _hostStateServerAt);
      return;
    }
    if (serverAt > 0 && serverAt < _lastAppliedServerAt && !force) return;
    _applyingState = true;
    try {
      final track = _trackFromJson(snap['track']);
      final queue = _tracksFromJson(snap['queue']);
      final playing = snap['playing'] == true;
      final buffering = snap['buffering'] == true;
      state = state.copyWith(
        hostPlaying: playing && !buffering,
        hostBuffering: buffering,
      );
      await _player.listenSetSpeed(_speedOf(snap));
      if (track == null) {
        await _player.listenPause();
        return;
      }
      final read = _readSnapshot(snap);
      final index = read.index;
      final target = _targetPosition(snap);
      final source = snap['source'] as String?;

      if (_loadedTrackId != track.id) {
        _loadedTrackId = track.id;
        _lastAppliedServerAt = serverAt;
        _loadedUnplayable = track.source == TrackSource.localFile;
        if (_loadedUnplayable) {
          await _player.showUnplayableListenTrack(
            track,
            queue: queue.isEmpty ? [track] : queue,
            index: index,
            position: target,
            source: source,
          );
        } else {
          await _player.playTrack(
            track,
            newQueue: queue.isEmpty ? [track] : queue,
            startAt: target,
            source: source,
            autoPlay: playing && !buffering && !_manualPause,
            fromListenAlong: true,
          );
          if (_manualPause) {
            await _player.listenPause();
          } else if (playing && !buffering && !_playerState.isBuffering) {
            // Loading the stream took time; line up with where the host is
            // now, not where they were when this update was sent.
            final liveTarget = _targetPosition(_hostState ?? snap);
            final drift = liveTarget - _player.livePosition;
            if (drift > const Duration(milliseconds: 120) ||
                drift < const Duration(milliseconds: -600)) {
              await _player.listenSeek(liveTarget);
            }
          }
        }
      } else {
        if (queue.isNotEmpty) _player.updateListenQueue(queue, index);
        if (!_loadedUnplayable) {
          final drift = target - _player.livePosition;
          if (buffering) {
            // The host is loading; leave the guest where it is and correct
            // once it knows where playback actually resumed.
          } else if (force ||
              drift > const Duration(milliseconds: 120) ||
              drift < const Duration(milliseconds: -600)) {
            await _player.listenSeek(target);
          }
          if (_manualPause) {
            // stay paused
          } else if (playing && !buffering) {
            if (!_playerState.isPlaying && !_playerState.isBuffering) {
              await _player.listenPlay();
            }
          } else if (!playing) {
            if (_playerState.isPlaying) await _player.listenPause();
          }
        }
        _lastAppliedServerAt = serverAt;
      }
    } catch (e) {
      debugPrint('[ListenAlong] Applying host state failed: $e');
    } finally {
      _applyingState = false;
    }
    final queued = _queuedState;
    _queuedState = null;
    if (queued != null) {
      await _applyHostState(queued.$1, queued.$2, force: force);
    }
  }

  void _startGuestTicker() {
    _guestTicker?.cancel();
    _guestTicker = Timer.periodic(_guestTick, (_) => _guestTickNow());
  }

  void _guestTickNow() {
    if (!state.isGuest || _applyingState) return;
    final snap = _hostState;
    if (snap == null || _loadedTrackId == null || _loadedUnplayable) return;
    final playing = snap['playing'] == true;
    final buffering = snap['buffering'] == true;
    final target = _targetPosition(snap);
    final actual = _player.livePosition;
    final drift = target - actual;
    final behind = drift > const Duration(seconds: 1) ? drift : Duration.zero;
    if (behind != state.behindBy) {
      state = state.copyWith(behindBy: behind);
    }
    if (_manualPause || buffering) return;
    if (playing) {
      if (!_playerState.isPlaying &&
          !_playerState.isBuffering &&
          _playerState.currentTrack?.id == _loadedTrackId) {
        unawaited(_player.listenPlay());
      }
      if ((drift > const Duration(milliseconds: 120) ||
              drift < const Duration(milliseconds: -600)) &&
          !_playerState.isBuffering) {
        unawaited(_player.listenSeek(target));
      }
    } else {
      if (_playerState.isPlaying) unawaited(_player.listenPause());
      if ((actual - target).abs() > const Duration(milliseconds: 300) &&
          !_playerState.isBuffering) {
        unawaited(_player.listenSeek(target));
      }
    }
  }

  /// The host's position right now, by the server's clock.
  Duration _targetPosition(Map<String, dynamic> snap) {
    final base = (snap['positionMs'] as num?)?.toInt() ?? 0;
    var ms = base;
    if (snap['playing'] == true) {
      final serverNow =
          DateTime.now().millisecondsSinceEpoch + _clockOffset.inMilliseconds;
      final at = _hostStateServerAt > 0
          ? _hostStateServerAt
          : _hostStateReceivedAt.millisecondsSinceEpoch;
      final elapsed = serverNow - at;
      if (elapsed > 0) ms += (elapsed * _speedOf(snap)).round();
    }
    final duration = (snap['durationMs'] as num?)?.toInt() ?? 0;
    if (duration > 0 && ms > duration) ms = duration;
    return Duration(milliseconds: math.max(0, ms));
  }

  /// The host's playback speed, 0.5× to 2×.
  static double _speedOf(Map<String, dynamic> snap) {
    final value = (snap['speed'] as num?)?.toDouble();
    if (value == null || !value.isFinite) return 1;
    return value.clamp(0.5, 2.0).toDouble();
  }

  void _startPing() {
    _pingTimer?.cancel();
    _ping();
    _pingTimer = Timer.periodic(_pingEvery, (_) => _ping());
  }

  void _ping() {
    if (!state.isGuest || _socket == null) return;
    final sentAt = DateTime.now().millisecondsSinceEpoch;
    _send({'type': 'ping', 't': sentAt});
  }

  Future<void> _onEnded(String reason) async {
    final host = state.hostName;
    await leave(quiet: true);
    _player.showNotice(
      reason == 'host-left'
          ? '$host left the listen along'
          : 'The listen along ended',
    );
  }

  Future<void> _onKicked() async {
    await leave(quiet: true);
    _player.showNotice('You were removed from the listen along');
  }

  // ---------------------------------------------------------------------------
  // Helpers

  Future<String> _localDeviceId() async {
    if (_deviceId != null) return _deviceId!;
    final prefs = await SharedPreferences.getInstance();
    var id = prefs.getString(_prefDeviceId);
    if (id == null || !RegExp(r'^[A-Za-z0-9_-]{8,64}$').hasMatch(id)) {
      id = const Uuid().v4();
      await prefs.setString(_prefDeviceId, id);
    }
    return _deviceId = id;
  }

  Future<void> _loadUsername() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = _cleanName(prefs.getString(_prefUsername));
      if (saved == null) return;
      _savedUsername = saved;
      if (state.username.isEmpty) {
        state = state.copyWith(username: saved);
      }
    } catch (e) {
      debugPrint('[ListenAlong] Loading the name failed: $e');
    }
  }

  /// The name to show in the room: what the user typed, else the name saved
  /// from an earlier room, else the device name.
  Future<String> _resolveName(String? username, String fallback) async {
    await _usernameLoad;
    final picked =
        _cleanName(username) ?? _cleanName(state.username) ?? _savedUsername;
    if (picked != null && picked != _savedUsername) await _saveUsername(picked);
    return picked ?? fallback;
  }

  Future<void> _saveUsername(String name) async {
    _savedUsername = name;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefUsername, name);
    } catch (e) {
      debugPrint('[ListenAlong] Saving the name failed: $e');
    }
  }

  /// One line, no double spaces, at most [_maxNameLength] characters.
  static String? _cleanName(String? raw) {
    if (raw == null) return null;
    var name = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (name.isEmpty) return null;
    if (name.length > _maxNameLength) {
      name = name.substring(0, _maxNameLength).trim();
    }
    return name.isEmpty ? null : name;
  }

  /// The room is over, but the chosen name stays prefilled in the dialog.
  ListenState _idleState() {
    return ListenState(username: _savedUsername ?? '');
  }

  void _fail(String message, {bool quiet = false}) {
    state = state.copyWith(error: message);
    if (!quiet) _player.showNotice(message);
  }

  void _cleanupTimers() {
    _connectTimer?.cancel();
    _connectTimer = null;
    _hostHeartbeat?.cancel();
    _hostHeartbeat = null;
    _hostSendSoon?.cancel();
    _hostSendSoon = null;
    _guestTicker?.cancel();
    _guestTicker = null;
    _pingTimer?.cancel();
    _pingTimer = null;
    _retryDelay = const Duration(seconds: 1);
    _failedConnects = 0;
  }

  String _messageFor(DioException e) {
    final data = e.response?.data;
    if (data is Map && data['error'] is String) return data['error'] as String;
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.sendTimeout:
        return 'The listen along service is taking too long';
      case DioExceptionType.connectionError:
      case DioExceptionType.unknown:
        return "Can't reach the listen along service";
      default:
        return 'Something went wrong';
    }
  }

  static MusicTrack? _trackFromJson(Object? json) {
    if (json is! Map) return null;
    try {
      return MusicTrack.fromJson(Map<String, dynamic>.from(json));
    } catch (_) {
      return null;
    }
  }

  static List<MusicTrack> _tracksFromJson(Object? json) {
    if (json is! List) return [];
    return [for (final item in json) ?_trackFromJson(item)];
  }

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

  static List<ListenGuest> _guestsFrom(Object? json) {
    if (json is! List) return const [];
    return [
      for (final item in json)
        if (item is Map && item['id'] is String)
          ListenGuest(
            id: item['id'] as String,
            name: item['name'] as String? ?? 'Someone',
            platform: item['platform'] as String? ?? '',
            joinedAt:
                _dateFrom(item['joinedAt']) ??
                DateTime.fromMillisecondsSinceEpoch(0),
          ),
    ];
  }

  static DateTime? _dateFrom(Object? value) {
    final ms = (value as num?)?.toInt();
    if (ms == null || ms <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }

  @override
  void dispose() {
    _closing = true;
    _connectTimer?.cancel();
    _hostHeartbeat?.cancel();
    _hostSendSoon?.cancel();
    _guestTicker?.cancel();
    _pingTimer?.cancel();
    try {
      _socket?.close();
    } catch (_) {}
    super.dispose();
  }
}

final listenAlongProvider =
    StateNotifierProvider<ListenAlongController, ListenState>(
      (ref) => ListenAlongController(ref),
    );
