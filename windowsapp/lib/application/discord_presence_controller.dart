import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ascent_core/core/constants/app_constants.dart';

import '../core/platform/discord_ipc.dart';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/application/lyrics_controller.dart';
import 'package:ascent_core/application/sync_controller.dart';
import 'package:ascent_core/application/artist_credits.dart';

enum DiscordStatus { notSetUp, off, waitingForDiscord, active }

/// A Discord account found running on this PC.
@immutable
class DiscordAccount {
  final String username;
  final String displayName;

  /// Whether the status is shown on this account.
  final bool selected;

  const DiscordAccount(
    this.username,
    this.displayName, {
    required this.selected,
  });
}

@immutable
class DiscordPresenceState {
  final bool enabled;
  final DiscordStatus status;
  final String? detail;
  final List<DiscordAccount> accounts;

  const DiscordPresenceState({
    this.enabled = true,
    this.status = DiscordStatus.notSetUp,
    this.detail,
    this.accounts = const [],
  });

  DiscordPresenceState copyWith({
    bool? enabled,
    DiscordStatus? status,
    String? detail,
    bool clearDetail = false,
    List<DiscordAccount>? accounts,
  }) => DiscordPresenceState(
    enabled: enabled ?? this.enabled,
    status: status ?? this.status,
    detail: clearDetail ? null : (detail ?? this.detail),
    accounts: accounts ?? this.accounts,
  );
}

/// What to show on Discord.
@immutable
class _Activity {
  final String title;
  final String artist;
  final String? lyric;
  final String? artUrl;
  final String? album;
  final int startMs;
  final int? endMs;

  const _Activity({
    required this.title,
    required this.artist,
    this.lyric,
    required this.artUrl,
    required this.album,
    required this.startMs,
    required this.endMs,
  });

  /// Changes only when what Discord displays would change (a few seconds of
  /// drift in the start time isn't worth an update).
  String get signature => '$title|$artist|$lyric|$artUrl|${startMs ~/ 3000}';

  Map<String, Object?> toJson(String? image) {
    // Discord needs 2-128 characters
    String fit(String s) => s.length < 2
        ? '$s  '
        : (s.length > 128 ? '${s.substring(0, 127)}…' : s);
    final cover =
        image != null && image.startsWith('https://') && image.length <= 256
        ? image
        : null;
    final stateText = (lyric != null && lyric!.trim().isNotEmpty)
        ? lyric!.trim()
        : (artist.isEmpty ? 'Unknown artist' : artist);
    return {
      // "Listening to …", named after the song rather than the app
      'type': 2,
      'status_display_type': 2,
      'details': fit(title),
      'state': fit(stateText),
      'assets': {
        'large_image': ?cover,
        'large_text': fit(album?.isNotEmpty == true ? album! : title),
      },
      'timestamps': {'start': startMs, 'end': ?endMs},
      'buttons': [
        {
          'label': 'Open source on GitHub',
          'url': 'https://github.com/vedolol/kazuro',
        },
      ],
    };
  }
}

final _ytThumbnail = RegExp(
  r'^https://(?:i\d?\.ytimg\.com|img\.youtube\.com)/vi/([A-Za-z0-9_-]{11})/',
);

/// Shows what's playing as a "Listening to `song`" status on Discord: this
/// PC's song, or, when the PC is idle, what a linked phone is playing.
///
/// Several Discords can run at once (e.g. Discord and Discord Canary on
/// different accounts); the status goes to the accounts picked in settings.
class DiscordPresenceController extends StateNotifier<DiscordPresenceState> {
  final Ref _ref;
  static const _prefEnabled = 'ascent_discord_enabled';
  static const _prefHiddenAccounts = 'ascent_discord_hidden_accounts';

  /// One connection per running Discord: pipe number -> handle, account.
  final Map<int, ({int handle, String? username, String? displayName})>
  _connections = {};

  /// Accounts the user unticked (stored by name, so new ones default to on).
  Set<String> _hiddenAccounts = {};
  final Map<String, String> _coverCache = {};

  DateTime _lastScan = DateTime.fromMillisecondsSinceEpoch(0);
  String? _shownSignature;
  _Activity? _wanted;
  Timer? _flushTimer;
  Timer? _retryTimer;
  Timer? _refreshTimer;
  DateTime _lastSent = DateTime.fromMillisecondsSinceEpoch(0);
  bool _busy = false;
  SharedPreferences? _prefs;

  DiscordPresenceController(this._ref) : super(const DiscordPresenceState()) {
    _start();
  }

  bool get _configured =>
      AppConstants.discordClientId.isNotEmpty && Platform.isWindows;

  DiscordStatus get _idleStatus => !_configured
      ? DiscordStatus.notSetUp
      : (state.enabled ? DiscordStatus.waitingForDiscord : DiscordStatus.off);

  Future<void> _start() async {
    _prefs = await SharedPreferences.getInstance();
    _hiddenAccounts = (_prefs!.getStringList(_prefHiddenAccounts) ?? const [])
        .toSet();
    state = state.copyWith(enabled: _prefs!.getBool(_prefEnabled) ?? true);
    state = state.copyWith(status: _idleStatus);
    if (!_configured) return;

    _ref.listen<AudioPlayerState>(audioPlayerProvider, (_, _) => _update());
    _ref.listen<LyricsState>(lyricsControllerProvider, (_, _) => _update());
    _ref.listen<SyncState>(syncControllerProvider, (_, _) => _update());
    _ref.listen(artistCreditsProvider, (_, _) => _update());
    // Ends a linked phone's song if it goes quiet, picks up a Discord opened
    // later, and re-sends to all
    _refreshTimer = Timer.periodic(const Duration(seconds: 60), (_) {
      _wanted = _currentActivity();
      _flush(force: true);
    });
    _update();
  }

  Future<void> setEnabled(bool enabled) async {
    await _prefs?.setBool(_prefEnabled, enabled);
    state = state.copyWith(enabled: enabled);
    state = state.copyWith(status: _idleStatus, clearDetail: true);
    _wanted = _currentActivity();
    await _flush(force: true);
  }

  /// Shows or stops showing the status on one of the running accounts.
  Future<void> setAccountSelected(String username, bool selected) async {
    if (selected) {
      _hiddenAccounts.remove(username);
    } else {
      _hiddenAccounts.add(username);
    }
    await _prefs?.setStringList(_prefHiddenAccounts, _hiddenAccounts.toList());
    _publishAccounts();
    _wanted = _currentActivity();
    await _flush(force: true);
  }

  /// Looks for running Discords now (e.g. when settings is opened).
  Future<void> refreshAccounts() async {
    if (!_configured) return;
    _lastScan = DateTime.fromMillisecondsSinceEpoch(0);
    _wanted = _currentActivity();
    await _flush(force: true);
  }

  void _publishAccounts() {
    final byName = <String, String>{
      for (final c in _connections.values)
        if (c.username != null) c.username!: c.displayName ?? c.username!,
    };
    state = state.copyWith(
      accounts: [
        for (final n in byName.keys.toList()..sort())
          DiscordAccount(n, byName[n]!, selected: !_hiddenAccounts.contains(n)),
      ],
    );
  }

  _Activity? _currentActivity() {
    if (!state.enabled) return null;
    final now = DateTime.now().millisecondsSinceEpoch;

    final player = _ref.read(audioPlayerProvider);
    final track = player.currentTrack;
    if (track != null && player.isPlaying) {
      final speed = player.speed > 0 ? player.speed : 1.0;
      final start = now - (player.position.inMilliseconds / speed).round();
      final end = player.duration > Duration.zero
          ? start + (player.duration.inMilliseconds / speed).round()
          : null;
      _ref.read(artistCreditsProvider.notifier).request(track);

      String? activeLyric;
      final lyrics = _ref.read(lyricsControllerProvider);
      if (lyrics.activeTrackId == track.id &&
          lyrics.hasLyrics &&
          !lyrics.isInstrumental &&
          lyrics.document.isSynced) {
        final index = lyrics.getActiveLineIndex(player.position);
        if (index >= 0 && index < lyrics.document.lines.length) {
          final text = lyrics.document.lines[index].rawText.trim();
          if (text.isNotEmpty) activeLyric = text;
        }
      }

      return _Activity(
        title: track.title,
        artist: artistNamesOf(track, _ref.read(artistCreditsProvider)),
        lyric: activeLyric,
        artUrl: track.artUrl,
        album: track.album,
        startMs: start,
        endMs: end,
      );
    }

    final remote = _ref.read(syncControllerProvider).remotePresence;
    if (remote != null && remote.playing) {
      final position = remote.position + DateTime.now().difference(remote.at);
      // The song should have ended and no update came: the phone went quiet
      if (remote.duration > Duration.zero &&
          position > remote.duration + const Duration(seconds: 30))
        return null;
      final start = now - position.inMilliseconds;
      return _Activity(
        title: remote.title,
        artist: remote.artist,
        artUrl: remote.artUrl,
        album: null,
        startMs: start,
        endMs: remote.duration > Duration.zero
            ? start + remote.duration.inMilliseconds
            : null,
      );
    }
    return null;
  }

  /// The cover to send to Discord. YouTube's standard thumbnails have black
  /// bars baked in (Discord shows the file as is), so use the widescreen
  /// version instead, which Discord crops to a square without bars.
  Future<String?> _coverFor(String? url) async {
    if (url == null) return null;
    final match = _ytThumbnail.firstMatch(url);
    if (match == null) return url;
    final id = match.group(1)!;
    final cached = _coverCache[id];
    if (cached != null) return cached;

    var cover =
        'https://i.ytimg.com/vi/$id/mqdefault.jpg'; // exists for every video
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
    try {
      final request = await client.headUrl(
        Uri.parse('https://i.ytimg.com/vi/$id/hq720.jpg'),
      );
      final response = await request.close().timeout(
        const Duration(seconds: 4),
      );
      await response.drain<void>();
      if (response.statusCode == 200)
        cover = 'https://i.ytimg.com/vi/$id/hq720.jpg';
    } catch (_) {
    } finally {
      client.close(force: true);
    }
    return _coverCache[id] = cover;
  }

  void _update() {
    if (!_configured) return;
    _wanted = _currentActivity();
    if (_wanted?.signature == _shownSignature) return;
    // Discord allows ~5 updates per 20 s; coalesce quick changes
    final wait =
        const Duration(seconds: 4) - DateTime.now().difference(_lastSent);
    _flushTimer?.cancel();
    _flushTimer = Timer(wait.isNegative ? Duration.zero : wait, _flush);
  }

  Future<void> _flush({bool force = false}) async {
    if (!_configured) return;
    if (_busy) {
      _flushTimer = Timer(
        const Duration(milliseconds: 500),
        () => _flush(force: force),
      );
      return;
    }
    final wanted = _wanted;
    if (!force && wanted?.signature == _shownSignature) return;

    _busy = true;
    try {
      // Look for Discords not connected yet (all of them the first time)
      if (_connections.isEmpty ||
          DateTime.now().difference(_lastScan) > const Duration(seconds: 50)) {
        _lastScan = DateTime.now();
        final clientId = AppConstants.discordClientId;
        final skip = _connections.keys.toSet();
        for (final c in await _connectAllInBackground(clientId, skip)) {
          _connections[c.pipe] = (
            handle: c.handle,
            username: c.username,
            displayName: c.displayName,
          );
        }
        _publishAccounts();
      }
      if (_connections.isEmpty) {
        state = state.copyWith(status: _idleStatus, clearDetail: true);
        _shownSignature = null;
        _retryTimer?.cancel();
        _retryTimer = Timer(
          const Duration(seconds: 20),
          () => _flush(force: true),
        );
        return;
      }

      final activity = wanted?.toJson(await _coverFor(wanted.artUrl));
      final nonce = DateTime.now().microsecondsSinceEpoch.toString();
      final targets = [
        for (final e in _connections.entries)
          (
            pipe: e.key,
            handle: e.value.handle,
            // Unticked accounts get an empty status (clears anything shown)
            payload: <String, Object?>{
              'cmd': 'SET_ACTIVITY',
              'args': {
                'pid': pid,
                if (activity != null &&
                    !_hiddenAccounts.contains(e.value.username))
                  'activity': activity,
              },
              'nonce': nonce,
            },
          ),
      ];
      final results = await _sendInBackground(targets);
      _lastSent = DateTime.now();

      String? error;
      for (final r in results) {
        if (r.result.broken) {
          // That Discord was closed; it's found again if it comes back
          _connections.remove(r.pipe);
        } else if (r.result.error != null) {
          error = r.result.error;
          debugPrint('[Discord] Rejected: $error');
        }
      }
      _publishAccounts();
      // Don't retry a rejected update in a loop; it's re-sent on the next change
      _shownSignature = wanted?.signature;

      if (!state.enabled) {
        state = state.copyWith(status: DiscordStatus.off, clearDetail: true);
      } else if (_connections.isEmpty) {
        state = state.copyWith(
          status: DiscordStatus.waitingForDiscord,
          clearDetail: true,
        );
        _retryTimer?.cancel();
        _retryTimer = Timer(
          const Duration(seconds: 20),
          () => _flush(force: true),
        );
      } else {
        state = error != null
            ? state.copyWith(
                status: DiscordStatus.waitingForDiscord,
                detail: error,
              )
            : state.copyWith(status: DiscordStatus.active, clearDetail: true);
      }
    } finally {
      _busy = false;
    }
  }

  @override
  void dispose() {
    _flushTimer?.cancel();
    _retryTimer?.cancel();
    _refreshTimer?.cancel();
    for (final c in _connections.values) {
      DiscordIpc(c.handle).close();
    }
    super.dispose();
  }
}

// Discord calls block while waiting for answers, so they run on another
// isolate. These are top-level on purpose: a closure created inside the
// controller can capture the controller itself, which can't be sent.
Future<List<({int pipe, int handle, String? username, String? displayName})>>
_connectAllInBackground(String clientId, Set<int> skip) =>
    Isolate.run(() => DiscordIpc.connectAll(clientId, skip: skip));

Future<List<({int pipe, ({bool broken, String? error}) result})>>
_sendInBackground(
  List<({int pipe, int handle, Map<String, Object?> payload})> targets,
) => Isolate.run(
  () => [
    for (final t in targets)
      (pipe: t.pipe, result: DiscordIpc(t.handle).send(t.payload)),
  ],
);

final discordPresenceProvider =
    StateNotifierProvider<DiscordPresenceController, DiscordPresenceState>(
      (ref) => DiscordPresenceController(ref),
    );
