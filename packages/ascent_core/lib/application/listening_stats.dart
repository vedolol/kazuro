import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/platform/device_info.dart';
import '../domain/models/music_track.dart';
import 'sync_controller.dart';

enum StatsSortMode { plays, time }

enum StatsScopeKind { all, phone, pc, device }

@immutable
class StatsScope {
  final StatsScopeKind kind;
  final String? deviceId;

  const StatsScope._(this.kind, [this.deviceId]);

  static const all = StatsScope._(StatsScopeKind.all);
  static const phone = StatsScope._(StatsScopeKind.phone);
  static const pc = StatsScope._(StatsScopeKind.pc);

  factory StatsScope.device(String id) =>
      StatsScope._(StatsScopeKind.device, id);

  @override
  bool operator ==(Object other) =>
      other is StatsScope && other.kind == kind && other.deviceId == deviceId;

  @override
  int get hashCode => Object.hash(kind, deviceId);
}

@immutable
class StatsDeviceInfo {
  final String id;
  final String name;
  final String platform;
  final bool isCurrent;
  final ListeningStats stats;

  const StatsDeviceInfo({
    required this.id,
    required this.name,
    required this.platform,
    required this.isCurrent,
    required this.stats,
  });

  bool get isPhone => platform == 'android' || platform == 'ios';
  bool get isPc => !isPhone && platform.isNotEmpty;
}

@immutable
class ListeningDayStat {
  final DateTime date;
  final int seconds;

  const ListeningDayStat({required this.date, required this.seconds});
}

@immutable
class TimeOfDayStats {
  final int morningSeconds;
  final int afternoonSeconds;
  final int eveningSeconds;
  final int nightSeconds;

  const TimeOfDayStats({
    this.morningSeconds = 0,
    this.afternoonSeconds = 0,
    this.eveningSeconds = 0,
    this.nightSeconds = 0,
  });

  int get totalSeconds =>
      morningSeconds + afternoonSeconds + eveningSeconds + nightSeconds;

  bool get isEmpty => totalSeconds <= 0;

  String get persona {
    if (isEmpty) return '';
    final maxVal = [
      morningSeconds,
      afternoonSeconds,
      eveningSeconds,
      nightSeconds,
    ].reduce((a, b) => a > b ? a : b);
    if (maxVal == nightSeconds) return 'Night Owl';
    if (maxVal == morningSeconds) return 'Early Bird';
    if (maxVal == afternoonSeconds) return 'Afternoon Listener';
    return 'Evening Regular';
  }
}

@immutable
class TrackListeningStat {
  final String id;
  final String title;
  final String artist;
  final String? artUrl;
  final int plays;
  final int seconds;
  final DateTime lastPlayed;

  const TrackListeningStat({
    required this.id,
    required this.title,
    required this.artist,
    required this.artUrl,
    required this.plays,
    required this.seconds,
    required this.lastPlayed,
  });

  TrackListeningStat copyWith({
    int? plays,
    int? seconds,
    DateTime? lastPlayed,
  }) {
    return TrackListeningStat(
      id: id,
      title: title,
      artist: artist,
      artUrl: artUrl,
      plays: plays ?? this.plays,
      seconds: seconds ?? this.seconds,
      lastPlayed: lastPlayed ?? this.lastPlayed,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'artist': artist,
    'artUrl': artUrl,
    'plays': plays,
    'seconds': seconds,
    'lastPlayed': lastPlayed.toIso8601String(),
  };

  factory TrackListeningStat.fromJson(Map<String, dynamic> json) {
    return TrackListeningStat(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? 'Unknown song',
      artist: json['artist'] as String? ?? '',
      artUrl: json['artUrl'] as String?,
      plays: (json['plays'] as num?)?.toInt() ?? 0,
      seconds: (json['seconds'] as num?)?.toInt() ?? 0,
      lastPlayed:
          DateTime.tryParse(json['lastPlayed'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}

@immutable
class ArtistListeningStat {
  final String name;
  final int plays;
  final int seconds;
  final String? artUrl;
  final int trackCount;

  const ArtistListeningStat({
    required this.name,
    required this.plays,
    required this.seconds,
    this.artUrl,
    this.trackCount = 1,
  });
}

@immutable
class ListeningStats {
  final int totalPlays;
  final int totalSeconds;
  final Map<String, TrackListeningStat> tracks;
  final Map<String, int> dailySeconds;
  final List<int> hourlySeconds;
  final String? deviceName;
  final String? devicePlatform;

  const ListeningStats({
    this.totalPlays = 0,
    this.totalSeconds = 0,
    this.tracks = const {},
    this.dailySeconds = const {},
    this.hourlySeconds = const [],
    this.deviceName,
    this.devicePlatform,
  });

  bool get isEmpty => totalPlays == 0 && totalSeconds == 0 && tracks.isEmpty;

  static String dateKey(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}-'
      '${dt.month.toString().padLeft(2, '0')}-'
      '${dt.day.toString().padLeft(2, '0')}';

  static DateTime? parseDateKey(String key) {
    final parts = key.split('-');
    if (parts.length != 3) return null;
    final y = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    final d = int.tryParse(parts[2]);
    if (y == null || m == null || d == null) return null;
    return DateTime(y, m, d);
  }

  List<TrackListeningStat> get topTracks {
    final list = tracks.values.toList()
      ..sort((a, b) {
        final byPlays = b.plays.compareTo(a.plays);
        if (byPlays != 0) return byPlays;
        final bySeconds = b.seconds.compareTo(a.seconds);
        if (bySeconds != 0) return bySeconds;
        return b.lastPlayed.compareTo(a.lastPlayed);
      });
    return list;
  }

  List<TrackListeningStat> get topTracksByTime {
    final list = tracks.values.toList()
      ..sort((a, b) {
        final bySeconds = b.seconds.compareTo(a.seconds);
        if (bySeconds != 0) return bySeconds;
        final byPlays = b.plays.compareTo(a.plays);
        if (byPlays != 0) return byPlays;
        return b.lastPlayed.compareTo(a.lastPlayed);
      });
    return list;
  }

  List<TrackListeningStat> get recentTracks {
    final list = tracks.values.toList()
      ..sort((a, b) {
        final byRecent = b.lastPlayed.compareTo(a.lastPlayed);
        if (byRecent != 0) return byRecent;
        return b.plays.compareTo(a.plays);
      });
    return list;
  }

  TrackListeningStat? get mostPopular =>
      topTracks.isEmpty ? null : topTracks.first;

  List<ArtistListeningStat> _buildArtists({required bool byTime}) {
    final byArtist =
        <
          String,
          ({
            int plays,
            int seconds,
            int trackCount,
            String? artUrl,
            int bestMetric,
          })
        >{};
    for (final track in tracks.values) {
      final name = track.artist.trim().isEmpty
          ? 'Unknown artist'
          : track.artist;
      final current = byArtist[name];
      final metric = byTime ? track.seconds : track.plays;
      if (current == null) {
        byArtist[name] = (
          plays: track.plays,
          seconds: track.seconds,
          trackCount: 1,
          artUrl: track.artUrl,
          bestMetric: metric,
        );
      } else {
        final useNewArt =
            track.artUrl != null &&
            track.artUrl!.isNotEmpty &&
            (current.artUrl == null || metric > current.bestMetric);
        byArtist[name] = (
          plays: current.plays + track.plays,
          seconds: current.seconds + track.seconds,
          trackCount: current.trackCount + 1,
          artUrl: useNewArt ? track.artUrl : current.artUrl,
          bestMetric: useNewArt ? metric : current.bestMetric,
        );
      }
    }
    final list =
        [
          for (final entry in byArtist.entries)
            ArtistListeningStat(
              name: entry.key,
              plays: entry.value.plays,
              seconds: entry.value.seconds,
              artUrl: entry.value.artUrl,
              trackCount: entry.value.trackCount,
            ),
        ]..sort((a, b) {
          if (byTime) {
            final bySeconds = b.seconds.compareTo(a.seconds);
            if (bySeconds != 0) return bySeconds;
            return b.plays.compareTo(a.plays);
          }
          final byPlays = b.plays.compareTo(a.plays);
          if (byPlays != 0) return byPlays;
          return b.seconds.compareTo(a.seconds);
        });
    return list;
  }

  List<ArtistListeningStat> get topArtists => _buildArtists(byTime: false);

  List<ArtistListeningStat> get topArtistsByTime => _buildArtists(byTime: true);

  int get uniqueArtists => topArtists.length;

  int get averageTrackSeconds =>
      totalPlays <= 0 ? 0 : (totalSeconds / totalPlays).round();

  int secondsOn(DateTime day) => dailySeconds[dateKey(day)] ?? 0;

  int get todaySeconds => secondsOn(DateTime.now());

  int secondsInLastDays(int days, {DateTime? now}) {
    final today = now ?? DateTime.now();
    var sum = 0;
    for (var i = 0; i < days; i++) {
      sum += secondsOn(today.subtract(Duration(days: i)));
    }
    return sum;
  }

  int get weekSeconds => secondsInLastDays(7);

  List<ListeningDayStat> lastDays(int days, {DateTime? now}) {
    final anchor = now ?? DateTime.now();
    final today = DateTime(anchor.year, anchor.month, anchor.day);
    return [
      for (var i = days - 1; i >= 0; i--)
        () {
          final day = today.subtract(Duration(days: i));
          return ListeningDayStat(date: day, seconds: secondsOn(day));
        }(),
    ];
  }

  ListeningDayStat? get peakDay {
    ListeningDayStat? best;
    for (final entry in dailySeconds.entries) {
      if (entry.value <= 0) continue;
      final date = parseDateKey(entry.key);
      if (date == null) continue;
      if (best == null || entry.value > best.seconds) {
        best = ListeningDayStat(date: date, seconds: entry.value);
      }
    }
    return best;
  }

  int currentStreak({DateTime? now}) {
    final anchor = now ?? DateTime.now();
    var day = DateTime(anchor.year, anchor.month, anchor.day);
    if (secondsOn(day) <= 0) {
      day = day.subtract(const Duration(days: 1));
      if (secondsOn(day) <= 0) return 0;
    }
    var streak = 0;
    while (secondsOn(day) > 0) {
      streak++;
      day = day.subtract(const Duration(days: 1));
    }
    return streak;
  }

  int get longestStreak {
    final activeDays = <DateTime>[];
    for (final entry in dailySeconds.entries) {
      if (entry.value <= 0) continue;
      final parsed = parseDateKey(entry.key);
      if (parsed != null) activeDays.add(parsed);
    }
    if (activeDays.isEmpty) return 0;
    activeDays.sort();
    var best = 1;
    var current = 1;
    for (var i = 1; i < activeDays.length; i++) {
      final diff = activeDays[i].difference(activeDays[i - 1]).inDays;
      if (diff == 1) {
        current++;
        if (current > best) best = current;
      } else if (diff > 1) {
        current = 1;
      }
    }
    return best;
  }

  TimeOfDayStats get timeOfDay {
    if (hourlySeconds.length < 24) return const TimeOfDayStats();
    var morning = 0;
    var afternoon = 0;
    var evening = 0;
    var night = 0;
    for (var h = 0; h < 24; h++) {
      final sec = hourlySeconds[h];
      if (sec <= 0) continue;
      if (h >= 5 && h < 12) {
        morning += sec;
      } else if (h >= 12 && h < 17) {
        afternoon += sec;
      } else if (h >= 17 && h < 22) {
        evening += sec;
      } else {
        night += sec;
      }
    }
    return TimeOfDayStats(
      morningSeconds: morning,
      afternoonSeconds: afternoon,
      eveningSeconds: evening,
      nightSeconds: night,
    );
  }

  ListeningStats copyWith({
    int? totalPlays,
    int? totalSeconds,
    Map<String, TrackListeningStat>? tracks,
    Map<String, int>? dailySeconds,
    List<int>? hourlySeconds,
    String? deviceName,
    String? devicePlatform,
  }) {
    return ListeningStats(
      totalPlays: totalPlays ?? this.totalPlays,
      totalSeconds: totalSeconds ?? this.totalSeconds,
      tracks: tracks ?? this.tracks,
      dailySeconds: dailySeconds ?? this.dailySeconds,
      hourlySeconds: hourlySeconds ?? this.hourlySeconds,
      deviceName: deviceName ?? this.deviceName,
      devicePlatform: devicePlatform ?? this.devicePlatform,
    );
  }

  /// Both sets of stats added up (e.g. this device's and another's).
  ListeningStats operator +(ListeningStats other) {
    if (other.isEmpty) return this;
    if (isEmpty) return other;
    final merged = <String, TrackListeningStat>{...tracks};
    for (final entry in other.tracks.entries) {
      final existing = merged[entry.key];
      merged[entry.key] = existing == null
          ? entry.value
          : existing.copyWith(
              plays: existing.plays + entry.value.plays,
              seconds: existing.seconds + entry.value.seconds,
              lastPlayed: entry.value.lastPlayed.isAfter(existing.lastPlayed)
                  ? entry.value.lastPlayed
                  : existing.lastPlayed,
            );
    }
    final mergedDaily = <String, int>{...dailySeconds};
    for (final entry in other.dailySeconds.entries) {
      mergedDaily[entry.key] = (mergedDaily[entry.key] ?? 0) + entry.value;
    }
    final mergedHourly = _mergeHourly(hourlySeconds, other.hourlySeconds);
    return ListeningStats(
      totalPlays: totalPlays + other.totalPlays,
      totalSeconds: totalSeconds + other.totalSeconds,
      tracks: merged,
      dailySeconds: mergedDaily,
      hourlySeconds: mergedHourly,
    );
  }

  static List<int> _mergeHourly(List<int> a, List<int> b) {
    if (a.isEmpty && b.isEmpty) return const [];
    return [
      for (var h = 0; h < 24; h++)
        (h < a.length ? a[h] : 0) + (h < b.length ? b[h] : 0),
    ];
  }

  /// The same totals with only the [count] most played songs (small enough
  /// to sync).
  ListeningStats top(int count) {
    final trimmedTracks = tracks.length <= count
        ? tracks
        : {for (final t in topTracks.take(count)) t.id: t};
    Map<String, int> trimmedDaily = dailySeconds;
    if (dailySeconds.length > 60) {
      final keys = dailySeconds.keys.toList()..sort();
      final kept = keys.skip(keys.length - 60);
      trimmedDaily = {for (final k in kept) k: dailySeconds[k]!};
    }
    return ListeningStats(
      totalPlays: totalPlays,
      totalSeconds: totalSeconds,
      tracks: trimmedTracks,
      dailySeconds: trimmedDaily,
      hourlySeconds: hourlySeconds,
      deviceName: deviceName,
      devicePlatform: devicePlatform,
    );
  }

  Map<String, Object?> toJson() => {
    'totalPlays': totalPlays,
    'totalSeconds': totalSeconds,
    'tracks': {
      for (final entry in tracks.entries) entry.key: entry.value.toJson(),
    },
    if (dailySeconds.isNotEmpty) 'dailySeconds': dailySeconds,
    if (hourlySeconds.isNotEmpty) 'hourlySeconds': hourlySeconds,
    if (deviceName != null) 'deviceName': deviceName,
    if (devicePlatform != null) 'devicePlatform': devicePlatform,
  };

  factory ListeningStats.fromJson(Map<String, dynamic> json) {
    final rawTracks = json['tracks'];
    final rawDaily = json['dailySeconds'];
    final rawHourly = json['hourlySeconds'];
    final parsedHourly = <int>[];
    if (rawHourly is List && rawHourly.length >= 24) {
      for (var i = 0; i < 24; i++) {
        parsedHourly.add((rawHourly[i] as num?)?.toInt() ?? 0);
      }
    }
    return ListeningStats(
      totalPlays: (json['totalPlays'] as num?)?.toInt() ?? 0,
      totalSeconds: (json['totalSeconds'] as num?)?.toInt() ?? 0,
      tracks: {
        if (rawTracks is Map)
          for (final entry in rawTracks.entries)
            if (entry.value is Map)
              entry.key.toString(): TrackListeningStat.fromJson(
                Map<String, dynamic>.from(entry.value as Map),
              ),
      },
      dailySeconds: {
        if (rawDaily is Map)
          for (final entry in rawDaily.entries)
            if (entry.value is num)
              entry.key.toString(): (entry.value as num).toInt(),
      },
      hourlySeconds: parsedHourly,
      deviceName: json['deviceName'] as String?,
      devicePlatform: json['devicePlatform'] as String?,
    );
  }
}

/// Listening stats of all the user's devices: this device's own (saved
/// here, and synced as `stats:<device id>`) plus the other linked devices'.
class ListeningStatsController extends StateNotifier<ListeningStats> {
  static const _prefKey = 'ascent_listening_stats_v1';

  final Ref? _ref;
  SharedPreferences? _prefs;
  Timer? _saveTimer;

  String _ownId = 'local';
  String _ownName = Platform.isAndroid ? 'This phone' : 'This PC';
  String _ownPlatform = Platform.operatingSystem;

  /// This device's stats.
  ListeningStats _own = const ListeningStats();

  /// Other devices' stats, by device id.
  final Map<String, ListeningStats> _others = {};

  ListeningStatsController([this._ref]) : super(const ListeningStats()) {
    _load();
  }

  List<StatsDeviceInfo> get devices {
    final connected =
        _ref?.read(syncControllerProvider).devices ?? const <ConnectDevice>[];
    final byId = {for (final d in connected) d.id: d};

    final list = <StatsDeviceInfo>[
      StatsDeviceInfo(
        id: _ownId,
        name: _ownName,
        platform: _ownPlatform,
        isCurrent: true,
        stats: _own,
      ),
    ];

    final others = <StatsDeviceInfo>[];
    for (final entry in _others.entries) {
      if (entry.value.isEmpty) continue;
      final peer = byId[entry.key];
      final platform =
          entry.value.devicePlatform ?? peer?.platform ?? '';
      final fallbackName = platform == 'android'
          ? 'Phone'
          : (platform.isNotEmpty ? 'PC' : 'Other device');
      final name = entry.value.deviceName ?? peer?.name ?? fallbackName;
      others.add(
        StatsDeviceInfo(
          id: entry.key,
          name: name,
          platform: platform,
          isCurrent: false,
          stats: entry.value,
        ),
      );
    }
    others.sort((a, b) => b.stats.totalSeconds.compareTo(a.stats.totalSeconds));
    list.addAll(others);
    return list;
  }

  ListeningStats statsForScope(StatsScope scope) {
    if (scope.kind == StatsScopeKind.all) return state;
    final allDevices = devices;
    if (scope.kind == StatsScopeKind.device) {
      for (final d in allDevices) {
        if (d.id == scope.deviceId) return d.stats;
      }
      return const ListeningStats();
    }
    var sum = const ListeningStats();
    for (final d in allDevices) {
      final match = scope.kind == StatsScopeKind.phone ? d.isPhone : d.isPc;
      if (match) sum = sum + d.stats;
    }
    return sum;
  }

  void _setOwn(ListeningStats own) {
    _own = own.copyWith(deviceName: _ownName, devicePlatform: _ownPlatform);
    var all = _own;
    for (final other in _others.values) {
      all = all + other;
    }
    state = all;
  }

  Future<void> _resolveLocalDevice() async {
    try {
      final info = await DeviceInfo.local();
      if (!mounted) return;
      _ownName = info.name;
      _ownPlatform = info.platform;
      _setOwn(_own);
    } catch (_) {}
  }

  Future<void> _startSync() async {
    final ref = _ref;
    if (ref == null) return;
    final sync = ref.read(syncControllerProvider.notifier);
    final me = await sync.deviceIdReady;
    if (!mounted) return;
    _ownId = me;
    sync.syncValue(
      'stats:$me',
      read: () => _own.isEmpty ? null : _own.top(400).toJson(),
      apply: (_) {}, // only this device changes its own stats
    );
    sync.watchValues('stats:', (name, value) {
      final device = name.substring(6);
      if (device == me || value is! Map) return;
      _others[device] = ListeningStats.fromJson(
        Map<String, dynamic>.from(value),
      );
      if (mounted) _setOwn(_own);
    });
  }

  void _ownChanged() {
    _scheduleSave();
    _ref
        ?.read(syncControllerProvider.notifier)
        .valueChanged(delay: const Duration(seconds: 60));
  }

  Future<void> _load() async {
    unawaited(_resolveLocalDevice());
    _prefs = await SharedPreferences.getInstance();
    unawaited(_startSync());
    final raw = _prefs?.getString(_prefKey);
    if (raw == null) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final saved = ListeningStats.fromJson(
          Map<String, dynamic>.from(decoded),
        );
        // Plays recorded while loading are added on top
        _setOwn(saved + _own);
      }
    } catch (error) {
      debugPrint('[ListeningStats] Could not read saved stats: $error');
    }
  }

  void recordPlay(MusicTrack track) {
    final existing = _own.tracks[track.id];
    final now = DateTime.now();
    final updatedTrack = existing == null
        ? TrackListeningStat(
            id: track.id,
            title: track.title,
            artist: track.artist,
            artUrl: track.artUrl,
            plays: 1,
            seconds: 0,
            lastPlayed: now,
          )
        : existing.copyWith(
            plays: existing.plays + 1,
            lastPlayed: now,
            seconds: existing.seconds,
          );
    _setOwn(
      _own.copyWith(
        totalPlays: _own.totalPlays + 1,
        tracks: {..._own.tracks, track.id: updatedTrack},
      ),
    );
    _ownChanged();
  }

  void addListening(MusicTrack track, int seconds) {
    if (seconds <= 0) return;
    final now = DateTime.now();
    final existing =
        _own.tracks[track.id] ??
        TrackListeningStat(
          id: track.id,
          title: track.title,
          artist: track.artist,
          artUrl: track.artUrl,
          plays: 0,
          seconds: 0,
          lastPlayed: now,
        );
    final key = ListeningStats.dateKey(now);
    final updatedDaily = Map<String, int>.from(_own.dailySeconds);
    updatedDaily[key] = (updatedDaily[key] ?? 0) + seconds;

    final updatedHourly = _own.hourlySeconds.length >= 24
        ? List<int>.from(_own.hourlySeconds)
        : List<int>.filled(24, 0);
    updatedHourly[now.hour] += seconds;

    _setOwn(
      _own.copyWith(
        totalSeconds: _own.totalSeconds + seconds,
        tracks: {
          ..._own.tracks,
          track.id: existing.copyWith(seconds: existing.seconds + seconds),
        },
        dailySeconds: updatedDaily,
        hourlySeconds: updatedHourly,
      ),
    );
    _ownChanged();
  }

  /// Clears this device's stats (other devices keep theirs).
  Future<void> reset() async {
    _saveTimer?.cancel();
    _setOwn(const ListeningStats());
    await _prefs?.remove(_prefKey);
    _ref
        ?.read(syncControllerProvider.notifier)
        .valueChanged(delay: const Duration(seconds: 2));
  }

  void _scheduleSave() {
    if (_prefs == null) return;
    _saveTimer ??= Timer(const Duration(seconds: 8), () {
      _saveTimer = null;
      _save();
    });
  }

  Future<void> _save() async {
    await _prefs?.setString(_prefKey, jsonEncode(_own.toJson()));
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    if (_prefs != null) _save();
    super.dispose();
  }
}

final listeningStatsProvider =
    StateNotifierProvider<ListeningStatsController, ListeningStats>(
      (ref) => ListeningStatsController(ref),
    );

final statsScopeProvider = StateProvider<StatsScope>((ref) => StatsScope.all);

final statsDevicesProvider = Provider<List<StatsDeviceInfo>>((ref) {
  ref.watch(listeningStatsProvider);
  ref.watch(syncControllerProvider.select((s) => s.devices));
  return ref.read(listeningStatsProvider.notifier).devices;
});

final scopedListeningStatsProvider = Provider<ListeningStats>((ref) {
  final all = ref.watch(listeningStatsProvider);
  final scope = ref.watch(statsScopeProvider);
  if (scope == StatsScope.all) return all;
  return ref.read(listeningStatsProvider.notifier).statsForScope(scope);
});
