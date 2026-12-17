import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants/app_constants.dart';
import '../core/platform/device_info.dart';
import '../domain/models/music_track.dart';
import '../domain/models/playlist.dart';
import 'artist_credits.dart';
import 'library_controller.dart';

enum SyncStatus { notLinked, connecting, connected, offline }

/// Another linked device with the app open right now.
@immutable
class ConnectDevice {
  final String id;
  final String name;

  /// 'windows' or 'android'.
  final String platform;

  const ConnectDevice({
    required this.id,
    required this.name,
    required this.platform,
  });

  bool get isPhone => platform == 'android';

  @override
  bool operator ==(Object other) =>
      other is ConnectDevice &&
      other.id == id &&
      other.name == name &&
      other.platform == platform;

  @override
  int get hashCode => Object.hash(id, name, platform);
}

/// What another linked device is playing (used for Discord on the PC).
@immutable
class RemotePresence {
  final String device;
  final String title;
  final String artist;
  final String? artUrl;
  final Duration duration;
  final Duration position;
  final bool playing;

  /// When [position] was measured, by this device's clock.
  final DateTime at;

  const RemotePresence({
    required this.device,
    required this.title,
    required this.artist,
    required this.artUrl,
    required this.duration,
    required this.position,
    required this.playing,
    required this.at,
  });
}

/// What another of the user's devices played last (its queue and position),
/// to carry on with here.
@immutable
class DeviceSession {
  final String deviceId;
  final String deviceName;
  final String platform;
  final MusicTrack track;
  final Duration position;
  final DateTime at;

  /// The full snapshot (see AudioPlayerController.snapshot).
  final Map<String, dynamic> snapshot;

  const DeviceSession({
    required this.deviceId,
    required this.deviceName,
    required this.platform,
    required this.track,
    required this.position,
    required this.at,
    required this.snapshot,
  });
}

@immutable
class SyncState {
  final SyncStatus status;
  final RemotePresence? remotePresence;

  /// The last session of each other linked device, newest first.
  final List<DeviceSession> sessions;

  /// Other linked devices with the app open (not this one).
  final List<ConnectDevice> devices;

  const SyncState({
    this.status = SyncStatus.notLinked,
    this.remotePresence,
    this.devices = const [],
    this.sessions = const [],
  });

  bool get isLinked => status != SyncStatus.notLinked;

  SyncState copyWith({
    SyncStatus? status,
    RemotePresence? remotePresence,
    bool clearPresence = false,
    List<ConnectDevice>? devices,
    List<DeviceSession>? sessions,
  }) => SyncState(
    status: status ?? this.status,
    remotePresence: clearPresence
        ? null
        : (remotePresence ?? this.remotePresence),
    devices: devices ?? this.devices,
    sessions: sessions ?? this.sessions,
  );
}

/// A value that syncs as a whole (see [SyncController.syncValue]).
class _SyncedValue {
  final Object? Function() read;
  final void Function(Object? value) apply;
  _SyncedValue(this.read, this.apply);
}

/// Keeps liked songs, hidden songs and playlists in sync between linked
/// devices through the sync service (link-worker/src/sync.js), and any other
/// value registered with [SyncController.syncValue] (settings, followed
/// artists, listening stats, each device's queue).
///
/// It remembers the last value of every entry it has seen from the server.
/// When the library changes it sends only entries that differ from that;
/// when changes arrive it records them first and then applies them, so they
/// are never sent back.
class SyncController extends StateNotifier<SyncState> {
  final Ref _ref;
  final Dio _http = Dio(
    BaseOptions(
      baseUrl: AppConstants.syncBaseUrl,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
    ),
  );

  static const _prefKey = 'ascent_sync_key';
  static const _prefSeq = 'ascent_sync_seq';
  static const _prefSeeded = 'ascent_sync_seeded';
  static const _prefKnown = 'ascent_sync_known';
  static const _prefDeviceId = 'ascent_device_id';

  SharedPreferences? _prefs;
  String? _key;
  int _seq = 0;
  bool _seeded = false;

  /// Entry key -> canonical JSON of its last known server value.
  Map<String, String> _known = {};

  WebSocket? _socket;
  Timer? _retryTimer;
  Duration _retryDelay = const Duration(seconds: 1);
  bool _caughtUp = false;

  /// This device, as other devices see it (for remote control). Empty
  /// until the settings have loaded.
  String get deviceId => _deviceId ?? '';
  String? _deviceId;
  final _relays =
      StreamController<({String from, Map<String, dynamic> msg})>.broadcast();

  /// Values synced besides the library, by name.
  final Map<String, _SyncedValue> _values = {};

  /// Listeners for values other devices own (names starting with a prefix).
  final Map<String, void Function(String name, Object? value)> _watchers = {};

  /// Values that arrived before anything registered for them.
  final Map<String, Object?> _pending = {};
  Timer? _valueTimer;
  final Completer<String> _deviceIdReady = Completer();

  SyncController(this._ref) : super(const SyncState()) {
    _start();
  }

  /// This device's id, once the settings have loaded.
  Future<String> get deviceIdReady => _deviceIdReady.future;

  /// An id for the user's linked devices together (derived from the sync
  /// key, which it doesn't reveal), or null when this device isn't linked.
  String? get accountId {
    final key = _key;
    if (key == null) return null;
    return sha256
        .convert(utf8.encode('ascent-account:$key'))
        .toString()
        .substring(0, 24);
  }

  /// Syncs the value [read] returns (JSON-encodable; null = nothing yet) under
  /// [name]. [apply] receives the value when another device changes it; call
  /// [valueChanged] after changing it here.
  void syncValue(
    String name, {
    required Object? Function() read,
    required void Function(Object? value) apply,
  }) {
    _values[name] = _SyncedValue(read, apply);
    if (_pending.containsKey(name)) {
      final value = _pending.remove(name);
      if (_canonical(value) != _canonical(read())) apply(value);
    }
    valueChanged();
  }

  /// Calls [onValue] for every synced value whose name starts with [prefix]
  /// (values other devices own, like their stats), also for ones that
  /// arrived earlier.
  void watchValues(
    String prefix,
    void Function(String name, Object? value) onValue,
  ) {
    _watchers[prefix] = onValue;
    for (final name in [..._pending.keys]) {
      if (name.startsWith(prefix)) onValue(name, _pending.remove(name));
    }
    _known.forEach((key, json) {
      if (!key.startsWith('value:$prefix')) return;
      final name = key.substring(6);
      if (_values.containsKey(name)) return;
      try {
        onValue(name, (jsonDecode(json) as Map)['value']);
      } catch (_) {}
    });
  }

  /// A synced value changed here: sends it after [delay] (changes in quick
  /// succession go out together).
  void valueChanged({Duration delay = const Duration(seconds: 2)}) {
    final due = DateTime.now().add(delay);
    // A send already planned sooner stays (values changing all the time,
    // like listening stats, still go out)
    if (_valueTimer?.isActive == true && !_valueDue.isAfter(due)) return;
    _valueTimer?.cancel();
    _valueDue = due;
    _valueTimer = Timer(delay, () {
      final library = _ref.read(libraryControllerProvider);
      if (library.isLibraryLoaded) _pushLocalChanges(library);
    });
  }

  DateTime _valueDue = DateTime.now();

  /// JSON with map keys sorted, so equal values compare equal however they
  /// were built.
  static String _canonical(Object? value) {
    Object? sort(Object? v) {
      if (v is Map) {
        final keys = v.keys.map((k) => k.toString()).toList()..sort();
        return {for (final k in keys) k: sort(v[k])};
      }
      if (v is List) return [for (final e in v) sort(e)];
      return v;
    }

    return jsonEncode(sort(value));
  }

  Future<void> _start() async {
    final prefs = _prefs = await SharedPreferences.getInstance();
    _key = prefs.getString(_prefKey);
    _seq = prefs.getInt(_prefSeq) ?? 0;
    _seeded = prefs.getBool(_prefSeeded) ?? false;
    var id = prefs.getString(_prefDeviceId);
    if (id == null) {
      final random = math.Random.secure();
      const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
      id = List.generate(20, (_) => chars[random.nextInt(chars.length)]).join();
      await prefs.setString(_prefDeviceId, id);
    }
    _deviceId = id;
    if (!_deviceIdReady.isCompleted) _deviceIdReady.complete(id);
    final known = prefs.getString(_prefKnown);
    if (known != null) {
      try {
        _known = Map<String, String>.from(jsonDecode(known) as Map);
      } catch (_) {}
    }

    _ref.listen<LibraryState>(libraryControllerProvider, (_, library) {
      if (library.isLibraryLoaded) _pushLocalChanges(library);
    });
    // Recently played (without local files: their paths are this device's)
    syncValue(
      'recent',
      read: () {
        final library = _ref.read(libraryControllerProvider);
        if (!library.isLibraryLoaded) return null;
        return [
          for (final t in library.recentlyPlayed)
            if (t.source != TrackSource.localFile) t.toJson(),
        ];
      },
      apply: (value) {
        if (value is! List) return;
        _ref.read(libraryControllerProvider.notifier).applySyncedRecent([
          for (final t in value)
            if (t is Map) MusicTrack.fromJson(Map<String, dynamic>.from(t)),
        ]);
      },
    );
    watchValues('session:', _onSession);
    if (_key != null) {
      await _libraryLoaded();
      _connect();
    }
  }

  void _onSession(String name, Object? value) {
    final device = name.substring(8);
    if (device == deviceId) return;
    final others = [
      for (final s in state.sessions)
        if (s.deviceId != device) s,
    ];
    try {
      if (value is Map && value['track'] is Map) {
        final snap = Map<String, dynamic>.from(value);
        others.add(
          DeviceSession(
            deviceId: device,
            deviceName: snap['device'] as String? ?? 'Another device',
            platform: snap['platform'] as String? ?? '',
            track: MusicTrack.fromJson(
              Map<String, dynamic>.from(snap['track'] as Map),
            ),
            position: Duration(
              milliseconds: (snap['positionMs'] as num?)?.toInt() ?? 0,
            ),
            at: DateTime.fromMillisecondsSinceEpoch(
              (snap['at'] as num?)?.toInt() ?? 0,
            ),
            snapshot: snap,
          ),
        );
      }
    } catch (e) {
      debugPrint('[Sync] Bad session from $device: $e');
    }
    others.sort((a, b) => b.at.compareTo(a.at));
    state = state.copyWith(sessions: others);
  }

  /// Sync compares against the library, so it must not start before the
  /// library has been read from disk (an empty list isn't "all deleted").
  Future<void> _libraryLoaded() {
    if (_ref.read(libraryControllerProvider).isLibraryLoaded)
      return Future.value();
    final done = Completer<void>();
    late final ProviderSubscription<bool> sub;
    sub = _ref.listen<bool>(
      libraryControllerProvider.select((s) => s.isLibraryLoaded),
      (_, loaded) {
        if (loaded && !done.isCompleted) {
          done.complete();
          sub.close();
        }
      },
    );
    return done.future;
  }

  // ---------------------------------------------------------------------------
  // Pairing

  /// A 6-digit code for linking another device (creates the synced library
  /// first if this device isn't linked yet).
  Future<({String code, DateTime expiresAt})> createPairingCode() async {
    if (_key == null) {
      final res = await _http.post<Map<String, dynamic>>('/sync/spaces');
      await _link(res.data!['key'] as String);
    }
    final res = await _http.post<Map<String, dynamic>>(
      '/sync/pair',
      options: Options(headers: {'authorization': 'Bearer $_key'}),
    );
    return (
      code: res.data!['code'] as String,
      expiresAt: DateTime.fromMillisecondsSinceEpoch(
        res.data!['expiresAt'] as int,
      ),
    );
  }

  /// Links this device using a code shown on another device. Returns an
  /// error message, or null on success.
  Future<String?> joinWithCode(String code) async {
    try {
      final res = await _http.post<Map<String, dynamic>>(
        '/sync/claim',
        data: {'code': code},
      );
      await _link(res.data!['key'] as String);
      return null;
    } on DioException catch (e) {
      if (e.response?.statusCode == 404)
        return 'That code is wrong or has expired.';
      if (e.response?.statusCode == 429)
        return 'Too many tries. Wait a few minutes and try again.';
      return "Couldn't reach the sync service. Check your internet connection.";
    }
  }

  Future<void> _link(String key) async {
    _disconnect();
    _key = key;
    _seq = 0;
    _seeded = false;
    _known = {};
    await _prefs!.setString(_prefKey, key);
    await _saveProgress();
    _connect();
  }

  /// Stops syncing on this device. Its library stays as it is.
  Future<void> unlink() async {
    _disconnect();
    _key = null;
    _known = {};
    await _prefs!.remove(_prefKey);
    await _prefs!.remove(_prefSeq);
    await _prefs!.remove(_prefSeeded);
    await _prefs!.remove(_prefKnown);
    state = const SyncState();
  }

  // ---------------------------------------------------------------------------
  // Connection

  Future<void> _connect() async {
    final key = _key;
    if (key == null || _socket != null) return;
    state = state.copyWith(status: SyncStatus.connecting);
    _caughtUp = false;
    try {
      final url =
          '${AppConstants.syncBaseUrl.replaceFirst('http', 'ws')}/sync/ws';
      final socket = await WebSocket.connect(
        url,
        headers: {'authorization': 'Bearer $key'},
      ).timeout(const Duration(seconds: 15));
      if (_key != key) {
        socket.close();
        return;
      }
      _socket = socket..pingInterval = const Duration(seconds: 30);
      _retryDelay = const Duration(seconds: 1);
      socket.listen(
        _onMessage,
        onDone: _onDisconnected,
        onError: (_) => _onDisconnected(),
        cancelOnError: true,
      );

      await _libraryLoaded();
      final library = _ref.read(libraryControllerProvider);
      if (!_seeded) {
        // First connection of this device: add its library without
        // overwriting what other devices already synced
        _send({
          'type': 'put',
          'items': [
            for (final e in _localEntries(library).entries)
              {'key': e.key, 'value': jsonDecode(e.value), 'ifAbsent': true},
          ],
        });
        _seeded = true;
        await _prefs!.setBool(_prefSeeded, true);
      } else {
        // Edits made while offline go first, so they win over older versions
        // from other devices
        _pushLocalChanges(library, beforeCatchUp: true);
      }
      _send({'type': 'hello', 'since': _seq});
      final me = await DeviceInfo.local();
      _send({
        'type': 'device',
        'device': {'id': deviceId, 'name': me.name, 'platform': me.platform},
      });
      state = state.copyWith(status: SyncStatus.connected);
    } catch (e) {
      debugPrint('[Sync] Connect failed: $e');
      _onDisconnected();
    }
  }

  void _onDisconnected() {
    _socket = null;
    if (_key == null) return;
    state = state.copyWith(status: SyncStatus.offline, devices: const []);
    _retryTimer?.cancel();
    _retryTimer = Timer(_retryDelay, _connect);
    _retryDelay = Duration(seconds: math.min(_retryDelay.inSeconds * 2, 30));
  }

  /// Reconnects right away (e.g. when the app comes back to the foreground).
  void reconnectNow() {
    if (_key == null || _socket != null) return;
    _retryTimer?.cancel();
    _retryDelay = const Duration(seconds: 1);
    _connect();
  }

  void _disconnect() {
    _retryTimer?.cancel();
    final socket = _socket;
    _socket = null;
    socket?.close();
  }

  void _send(Map<String, Object?> message) {
    try {
      _socket?.add(jsonEncode(message));
    } catch (e) {
      debugPrint('[Sync] Send failed: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Library <-> entries

  static Map<String, Object?> _likedValue(MusicTrack t) => {
    'liked': true,
    'track': t.toJson(),
  };
  static Map<String, Object?> _hiddenValue(MusicTrack t) => {
    'hidden': true,
    'track': t.toJson(),
  };
  static Map<String, Object?> _playlistValue(Playlist p) => {
    'playlist': p.toJson(),
  };

  /// Entries for everything currently in the library and the synced
  /// values, as canonical JSON.
  Map<String, String> _localEntries(LibraryState library) => {
    for (final t in library.likedTracks)
      'liked:${t.id}': jsonEncode(_likedValue(t)),
    for (final t in library.hiddenTracks)
      'hidden:${t.id}': jsonEncode(_hiddenValue(t)),
    for (final p in library.playlists)
      'playlist:${p.id}': jsonEncode(_playlistValue(p)),
    for (final e in _values.entries)
      if (_readValue(e.value) case final value?)
        'value:${e.key}': _canonical({'value': value}),
  };

  static Object? _readValue(_SyncedValue v) {
    try {
      return v.read();
    } catch (e) {
      debugPrint('[Sync] Could not read a synced value: $e');
      return null;
    }
  }

  static bool _isPresent(String json) {
    final v = jsonDecode(json);
    return v is Map &&
        (v['liked'] == true || v['hidden'] == true || v['playlist'] != null);
  }

  static Map<String, Object?> _removedValue(String key) =>
      switch (key.split(':').first) {
        'liked' => {'liked': false},
        'hidden' => {'hidden': false},
        _ => {'deleted': true},
      };

  void _pushLocalChanges(LibraryState library, {bool beforeCatchUp = false}) {
    // Before catching up, [_known] is only trustworthy if this device synced
    // before (it's saved between runs)
    if (_socket == null || (!_caughtUp && !(beforeCatchUp && _seeded))) return;
    final local = _localEntries(library);
    final items = <Map<String, Object?>>[];
    local.forEach((key, json) {
      if (_known[key] == json) return;
      items.add({
        'key': key,
        'value': jsonDecode(json),
        // A value this device never saw from the server may already be there
        // (another device's settings): keep that one, the server sends it
        if (key.startsWith('value:') && !_known.containsKey(key))
          'ifAbsent': true,
      });
    });
    _known.forEach((key, json) {
      if (key.startsWith('value:')) return; // values are never removed
      if (!local.containsKey(key) && _isPresent(json))
        items.add({'key': key, 'value': _removedValue(key)});
    });
    if (items.isEmpty) return;
    // Record now so this change isn't sent twice before the echo arrives
    // (not ifAbsent values: the server may answer with another one)
    for (final item in items) {
      if (item['ifAbsent'] == true) continue;
      final key = item['key'] as String;
      _known[key] = key.startsWith('value:')
          ? _canonical(item['value'])
          : jsonEncode(item['value']);
    }
    _send({'type': 'put', 'items': items});
  }

  Future<void> _onMessage(dynamic raw) async {
    final Map<String, dynamic> msg;
    try {
      msg = jsonDecode(raw as String) as Map<String, dynamic>;
    } catch (_) {
      return;
    }

    if (msg['type'] == 'presence') {
      _onPresence(msg['presence']);
      return;
    }
    if (msg['type'] == 'devices') {
      final devices = <ConnectDevice>[
        for (final d in (msg['devices'] as List? ?? const []).whereType<Map>())
          if (d['id'] is String && d['id'] != deviceId)
            ConnectDevice(
              id: d['id'] as String,
              name: (d['name'] as String?) ?? 'Device',
              platform: (d['platform'] as String?) ?? '',
            ),
      ];
      if (!listEquals(devices, state.devices))
        state = state.copyWith(devices: devices);
      return;
    }
    if (msg['type'] == 'relay') {
      final from = msg['from'];
      final body = msg['msg'];
      if (from is String && body is Map<String, dynamic>)
        _relays.add((from: from, msg: body));
      return;
    }
    if (msg['type'] != 'changes') return;

    final items = (msg['items'] as List<dynamic>? ?? [])
        .cast<Map<String, dynamic>>();
    await _applyRemote(items);
    _seq = math.max(_seq, (msg['seq'] as int?) ?? _seq);
    await _saveProgress();
    if (!_caughtUp) {
      _caughtUp = true;
      final library = _ref.read(libraryControllerProvider);
      if (library.isLibraryLoaded) _pushLocalChanges(library);
    }
  }

  Future<void> _applyRemote(List<Map<String, dynamic>> items) async {
    if (items.isEmpty) return;
    final libraryCtrl = _ref.read(libraryControllerProvider.notifier);
    final library = _ref.read(libraryControllerProvider);

    final liked = [...library.likedTracks];
    final hidden = [...library.hiddenTracks];
    final playlists = [...library.playlists];
    var changed = false;

    for (final item in items) {
      final key = item['key'] as String;
      final value = item['value'];
      if (value is! Map<String, dynamic>) continue;
      final id = key.substring(key.indexOf(':') + 1);

      try {
        switch (key.split(':').first) {
          case 'value':
            _known[key] = _canonical(value);
            _applyValue(key.substring(6), value['value']);
          case 'liked':
            final present = value['liked'] == true && value['track'] is Map;
            final track = present
                ? MusicTrack.fromJson(
                    Map<String, dynamic>.from(value['track'] as Map),
                  )
                : null;
            _known[key] = jsonEncode(present ? _likedValue(track!) : value);
            final i = liked.indexWhere((t) => t.id == id);
            if (track != null && i < 0) {
              liked.insert(0, track);
              changed = true;
            } else if (track == null && i >= 0) {
              liked.removeAt(i);
              changed = true;
            }
          case 'hidden':
            final present = value['hidden'] == true && value['track'] is Map;
            final track = present
                ? MusicTrack.fromJson(
                    Map<String, dynamic>.from(value['track'] as Map),
                  )
                : null;
            _known[key] = jsonEncode(present ? _hiddenValue(track!) : value);
            final i = hidden.indexWhere((t) => t.id == id);
            if (track != null && i < 0) {
              hidden.insert(0, track);
              changed = true;
            } else if (track == null && i >= 0) {
              hidden.removeAt(i);
              changed = true;
            }
          case 'playlist':
            final present = value['playlist'] is Map;
            final playlist = present
                ? Playlist.fromJson(
                    Map<String, dynamic>.from(value['playlist'] as Map),
                  )
                : null;
            _known[key] = jsonEncode(
              present ? _playlistValue(playlist!) : value,
            );
            final i = playlists.indexWhere((p) => p.id == id);
            if (playlist != null) {
              if (i < 0) {
                playlists.add(playlist);
              } else {
                playlists[i] = playlist;
              }
              changed = true;
            } else if (i >= 0) {
              playlists.removeAt(i);
              changed = true;
            }
        }
      } catch (e) {
        debugPrint('[Sync] Skipped bad entry $key: $e');
      }
    }

    if (changed)
      await libraryCtrl.applySynced(
        liked: liked,
        hidden: hidden,
        playlists: playlists,
      );
  }

  void _applyValue(String name, Object? value) {
    final synced = _values[name];
    if (synced != null) {
      // Our own value coming back unchanged needs nothing
      if (_canonical(value) == _canonical(_readValue(synced))) return;
      synced.apply(value);
      return;
    }
    for (final e in _watchers.entries) {
      if (name.startsWith(e.key)) {
        e.value(name, value);
        return;
      }
    }
    _pending[name] = value;
  }

  Future<void> _saveProgress() async {
    await _prefs!.setInt(_prefSeq, _seq);
    await _prefs!.setString(_prefKnown, jsonEncode(_known));
  }

  // ---------------------------------------------------------------------------
  // Remote control

  /// Messages from other devices (see connect_controller.dart).
  Stream<({String from, Map<String, dynamic> msg})> get relays =>
      _relays.stream;

  /// Sends [msg] to device [to], or to all other open devices.
  void relay(Map<String, Object?> msg, {String? to}) {
    _send({'type': 'relay', 'to': ?to, 'msg': msg});
  }

  // ---------------------------------------------------------------------------
  // Presence

  /// Tells linked devices what this device is playing.
  void sendPresence({
    required String device,
    required MusicTrack? track,
    required Duration position,
    required Duration duration,
    required bool playing,
  }) {
    _send({
      'type': 'presence',
      'presence': {
        'device': device,
        'title': track?.title,
        'artist': track == null
            ? null
            : artistNamesOf(track, _ref.read(artistCreditsProvider)),
        'artUrl': track?.artUrl,
        'durationMs': duration.inMilliseconds,
        'positionMs': position.inMilliseconds,
        'playing': playing && track != null,
        'sentAt': DateTime.now().millisecondsSinceEpoch,
      },
    });
  }

  void _onPresence(dynamic raw) {
    if (raw is! Map) return;
    final title = raw['title'];
    if (title is! String) {
      state = state.copyWith(clearPresence: true);
      return;
    }
    // Ignore stale reports (e.g. stored long ago and replayed on connect)
    final sentAt = raw['sentAt'] is int
        ? DateTime.fromMillisecondsSinceEpoch(raw['sentAt'] as int)
        : DateTime.now();
    final age = DateTime.now().difference(sentAt);
    if (age > const Duration(hours: 6)) {
      state = state.copyWith(clearPresence: true);
      return;
    }
    state = state.copyWith(
      remotePresence: RemotePresence(
        device: (raw['device'] as String?) ?? 'phone',
        title: title,
        artist: (raw['artist'] as String?) ?? '',
        artUrl: raw['artUrl'] as String?,
        duration: Duration(milliseconds: (raw['durationMs'] as int?) ?? 0),
        position:
            Duration(milliseconds: (raw['positionMs'] as int?) ?? 0) +
            (raw['playing'] == true && !age.isNegative ? age : Duration.zero),
        playing: raw['playing'] == true,
        at: DateTime.now(),
      ),
    );
  }

  @override
  void dispose() {
    _valueTimer?.cancel();
    _relays.close();
    _disconnect();
    super.dispose();
  }
}

final syncControllerProvider = StateNotifierProvider<SyncController, SyncState>(
  (ref) => SyncController(ref),
);
