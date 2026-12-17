import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_core/domain/models/music_track.dart';

import '../core/platform/voice_recognizer.dart';
import 'voice_action.dart';

/// How sure the recognizer must be before a song starts. Clearly spoken
/// phrases score 0.9 and up, similar-sounding ones mostly below 0.7.
enum VoiceSensitivity {
  strict('Strict', 0.9),
  balanced('Balanced', 0.8),
  relaxed('Relaxed', 0.6);

  final String label;
  final double threshold;

  const VoiceSensitivity(this.label, this.threshold);
}

/// "Say [phrase] to do this": control playback, or play one song, several
/// songs in order, or a whole playlist.
@immutable
class VoiceCommand {
  final String id;
  final String phrase;

  /// Set if this controls playback instead of playing something.
  final VoiceAction? action;

  /// How much [action] does, in its unit.
  final int amount;

  /// The chosen songs, in playing order. Empty: the whole playlist.
  final List<MusicTrack> songs;

  /// The playlist to play, or the one a single song was picked from. Null
  /// for Liked songs.
  final String? playlistId;

  /// Plays a playlist or several songs in random order.
  final bool shuffle;
  final bool enabled;

  const VoiceCommand({
    required this.id,
    required this.phrase,
    this.action,
    this.amount = 0,
    this.songs = const [],
    this.playlistId,
    this.shuffle = false,
    this.enabled = true,
  });

  bool get isPlaylist => action == null && songs.isEmpty;

  /// How the player names the playlist.
  String get playlistSource =>
      playlistId == null ? 'liked' : 'playlist:$playlistId';

  VoiceCommand withEnabled(bool enabled) => VoiceCommand(
    id: id,
    phrase: phrase,
    action: action,
    amount: amount,
    songs: songs,
    playlistId: playlistId,
    shuffle: shuffle,
    enabled: enabled,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'phrase': phrase,
    if (action != null) 'action': action!.name,
    if (action != null) 'amount': amount,
    'songs': [for (final t in songs) t.toJson()],
    'playlistId': playlistId,
    'shuffle': shuffle,
    'enabled': enabled,
  };

  factory VoiceCommand.fromJson(Map<String, dynamic> json) => VoiceCommand(
    id: json['id'] as String,
    phrase: json['phrase'] as String,
    action: json['action'] == null
        ? null
        : VoiceAction.values.byName(json['action'] as String),
    amount: (json['amount'] as num?)?.toInt() ?? 0,
    songs: [
      // Commands saved by the first version have one 'track'
      for (final t in json['songs'] as List? ?? [json['track']])
        MusicTrack.fromJson(t as Map<String, dynamic>),
    ],
    playlistId: json['playlistId'] as String?,
    shuffle: json['shuffle'] == true,
    enabled: json['enabled'] != false,
  );
}

enum VoiceOutcome {
  played,
  done,
  alreadyPlaying,
  nothingToPlay,
  nothingPlaying,
  unsure,
}

@immutable
class VoiceCommandsState {
  final bool enabled;
  final List<VoiceCommand> commands;
  final VoiceSensitivity sensitivity;

  /// After the chosen song, go on with the playlist it was picked from.
  final bool continuePlaylist;

  /// Ids of the chosen microphone and language; empty: the Windows default.
  final String microphone;
  final String recognizer;

  final VoiceStatus status;

  /// The PC's own sound is removed from what the microphone hears.
  final bool echoCancelled;

  /// Commands whose phrase the recognizer can't listen for.
  final Set<String> badPhrases;

  /// The last phrase heard, and what came of it.
  final ({String phrase, VoiceOutcome outcome})? lastHeard;

  const VoiceCommandsState({
    this.enabled = false,
    this.commands = const [],
    this.sensitivity = VoiceSensitivity.balanced,
    this.continuePlaylist = true,
    this.microphone = '',
    this.recognizer = '',
    this.status = VoiceStatus.off,
    this.echoCancelled = false,
    this.badPhrases = const {},
    this.lastHeard,
  });

  VoiceCommandsState copyWith({
    bool? enabled,
    List<VoiceCommand>? commands,
    VoiceSensitivity? sensitivity,
    bool? continuePlaylist,
    String? microphone,
    String? recognizer,
    VoiceStatus? status,
    bool? echoCancelled,
    Set<String>? badPhrases,
    ({String phrase, VoiceOutcome outcome})? lastHeard,
  }) => VoiceCommandsState(
    enabled: enabled ?? this.enabled,
    commands: commands ?? this.commands,
    sensitivity: sensitivity ?? this.sensitivity,
    continuePlaylist: continuePlaylist ?? this.continuePlaylist,
    microphone: microphone ?? this.microphone,
    recognizer: recognizer ?? this.recognizer,
    status: status ?? this.status,
    echoCancelled: echoCancelled ?? this.echoCancelled,
    badPhrases: badPhrases ?? this.badPhrases,
    lastHeard: lastHeard ?? this.lastHeard,
  );
}

/// Plays music or controls playback when the user says a phrase. Listens while the app
/// is open (also minimized), once turned on in settings.
class VoiceCommandsController extends StateNotifier<VoiceCommandsState> {
  VoiceCommandsController(this._ref, this._recognizer)
    : super(const VoiceCommandsState()) {
    _recognizer
      ..onStatus = _onStatus
      ..onHeard = _onHeard
      ..onBadPhrase = _onBadPhrase;
    _loaded = _load();
  }

  static const _pref = 'ascent_voice_commands_v1';

  /// Ignores an echo or repeat right after a command worked.
  static const _cooldown = Duration(seconds: 2);

  /// Below this the sound wasn't much like the phrase: not worth showing.
  static const _unsureFrom = 0.45;

  final Ref _ref;
  final VoiceRecognizer _recognizer;
  late final Future<void> _loaded;
  DateTime? _playedAt;
  double? _volumeBeforeMute;
  bool _running = false;

  ValueListenable<double> get level => _recognizer.level;

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_pref);
      if (saved == null || !mounted) return;
      final json = jsonDecode(saved) as Map<String, dynamic>;
      state = state.copyWith(
        enabled: json['enabled'] == true,
        commands: [
          for (final c in json['commands'] as List? ?? const [])
            VoiceCommand.fromJson(c as Map<String, dynamic>),
        ],
        sensitivity: VoiceSensitivity.values.asNameMap()[json['sensitivity']],
        continuePlaylist: json['continuePlaylist'] != false,
        microphone: json['microphone'] as String?,
        recognizer: json['recognizer'] as String?,
      );
    } catch (e) {
      debugPrint('[VoiceCommands] Could not read the saved commands: $e');
    }
    _listen();
  }

  Future<void> _save() async {
    final json = jsonEncode({
      'enabled': state.enabled,
      'commands': [for (final c in state.commands) c.toJson()],
      'sensitivity': state.sensitivity.name,
      'continuePlaylist': state.continuePlaylist,
      'microphone': state.microphone,
      'recognizer': state.recognizer,
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_pref, json);
  }

  /// Starts, restarts or stops the recognizer to match the settings. The
  /// microphone is only open while there's something to listen for.
  void _listen() {
    final phrases = {
      if (state.enabled)
        for (final c in state.commands)
          if (c.enabled) c.id: cleanPhrase(c.phrase),
    };
    state = state.copyWith(badPhrases: const {});
    if (phrases.isNotEmpty) {
      _running = true;
      _recognizer.start(
        phrases,
        microphone: state.microphone,
        recognizer: state.recognizer,
      );
    } else if (_running) {
      _running = false;
      _recognizer.stop();
    }
  }

  // Changes wait for the saved settings, so they can't overwrite them
  Future<void> _change(
    VoiceCommandsState Function(VoiceCommandsState) change, {
    bool restart = true,
  }) async {
    await _loaded;
    if (!mounted) return;
    state = change(state);
    if (restart) _listen();
    await _save();
  }

  Future<void> setEnabled(bool on) => _change((s) => s.copyWith(enabled: on));

  Future<void> setSensitivity(VoiceSensitivity value) =>
      _change((s) => s.copyWith(sensitivity: value), restart: false);

  Future<void> setContinuePlaylist(bool on) =>
      _change((s) => s.copyWith(continuePlaylist: on), restart: false);

  Future<void> setMicrophone(String id) =>
      _change((s) => s.copyWith(microphone: id));

  Future<void> setRecognizer(String id) =>
      _change((s) => s.copyWith(recognizer: id));

  /// Adds a command, or replaces the one with [id]. Without [songs] it plays
  /// the whole playlist (Liked songs if [playlistId] is null), unless it's an
  /// [action].
  Future<void> saveCommand({
    String? id,
    required String phrase,
    VoiceAction? action,
    int amount = 0,
    List<MusicTrack> songs = const [],
    String? playlistId,
    bool shuffle = false,
  }) => _change((s) {
    final old = s.commands.where((c) => c.id == id).firstOrNull;
    final command = VoiceCommand(
      id: old?.id ?? const Uuid().v4(),
      phrase: phrase.trim(),
      action: action,
      amount: amount,
      songs: songs,
      playlistId: playlistId,
      shuffle: shuffle,
      enabled: old?.enabled ?? true,
    );
    return s.copyWith(
      commands: old == null
          ? [...s.commands, command]
          : [for (final c in s.commands) c.id == old.id ? command : c],
    );
  });

  /// The usual controls there are no commands for yet.
  List<VoiceAction> get missingStarters => [
    for (final action in VoiceAction.starters)
      if (!state.commands.any((c) => c.action == action) &&
          phraseProblem(action.suggestedPhrase(action.defaultAmount)) == null)
        action,
  ];

  /// Adds commands for the usual controls with their suggested phrases.
  Future<void> addStarters() async {
    await _loaded;
    await _change(
      (s) => s.copyWith(
        commands: [
          ...s.commands,
          for (final action in missingStarters)
            VoiceCommand(
              id: const Uuid().v4(),
              phrase: action.suggestedPhrase(action.defaultAmount),
              action: action,
              amount: action.defaultAmount,
            ),
        ],
      ),
    );
  }

  Future<void> setCommandEnabled(String id, bool on) => _change(
    (s) => s.copyWith(
      commands: [
        for (final c in s.commands) c.id == id ? c.withEnabled(on) : c,
      ],
    ),
  );

  Future<void> deleteCommand(String id) => _change(
    (s) => s.copyWith(
      commands: [
        for (final c in s.commands)
          if (c.id != id) c,
      ],
    ),
  );

  Future<void> showLevel(bool on) => _recognizer.setLevels(on);

  Future<({List<VoiceOption> microphones, List<VoiceOption> recognizers})>
  options() => _recognizer.options();

  /// The phrase as the recognizer gets it: words only, no punctuation.
  static String cleanPhrase(String phrase) => phrase
      .replaceAll('’', "'")
      .replaceAll(RegExp(r"[^\p{L}\p{M}\p{N}' ]", unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// Why [phrase] can't be used (for the command with [id]), or null.
  String? phraseProblem(String phrase, {String? id}) {
    final clean = cleanPhrase(phrase).toLowerCase();
    if (clean.isEmpty) return 'Type the phrase you want to say.';
    if (clean.replaceAll(RegExp(r"[ ']"), '').length < 4) {
      return 'Too short to recognize. Use a longer phrase.';
    }
    final taken = state.commands.any(
      (c) => c.id != id && cleanPhrase(c.phrase).toLowerCase() == clean,
    );
    return taken ? 'Another command already uses this phrase.' : null;
  }

  void _onStatus(VoiceStatus status, bool echoCancelled) {
    if (!mounted) return;
    state = state.copyWith(status: status, echoCancelled: echoCancelled);
  }

  void _onBadPhrase(String id) {
    if (!mounted) return;
    state = state.copyWith(badPhrases: {...state.badPhrases, id});
  }

  void _onHeard(String id, double confidence) {
    if (!mounted || !state.enabled) return;
    final command = state.commands
        .where((c) => c.id == id && c.enabled)
        .firstOrNull;
    if (command == null) return;

    void heard(VoiceOutcome outcome) => state = state.copyWith(
      lastHeard: (phrase: command.phrase, outcome: outcome),
    );
    if (confidence < state.sensitivity.threshold) {
      if (confidence >= _unsureFrom) heard(VoiceOutcome.unsure);
      return;
    }
    final action = command.action;
    if (action != null) {
      heard(_control(action, command.amount));
      return;
    }
    final now = DateTime.now();
    if (_playedAt != null && now.difference(_playedAt!) < _cooldown) return;
    final outcome = _play(command);
    if (outcome == VoiceOutcome.played) _playedAt = now;
    heard(outcome);
  }

  VoiceOutcome _control(VoiceAction action, int amount) {
    final player = _ref.read(audioPlayerProvider);
    final controller = _ref.read(audioPlayerProvider.notifier);
    final track = player.currentTrack;

    // These work without a song
    switch (action) {
      case VoiceAction.volumeUp:
        controller.setVolume(player.volume + amount / 100);
        return VoiceOutcome.done;
      case VoiceAction.volumeDown:
        controller.setVolume(player.volume - amount / 100);
        return VoiceOutcome.done;
      case VoiceAction.volumeSet:
        controller.setVolume(amount / 100);
        return VoiceOutcome.done;
      case VoiceAction.mute:
        if (player.volume > 0) _volumeBeforeMute = player.volume;
        controller.setVolume(0);
        return VoiceOutcome.done;
      case VoiceAction.unmute:
        if (player.volume == 0) {
          controller.setVolume(_volumeBeforeMute ?? 0.3);
        }
        return VoiceOutcome.done;
      case VoiceAction.shuffle:
        controller.toggleShuffle();
        return VoiceOutcome.done;
      case VoiceAction.repeatOff:
        controller.setRepeatMode(PlaybackRepeatMode.off);
        return VoiceOutcome.done;
      case VoiceAction.faster:
        controller.setSpeed(player.speed + amount / 100);
        return VoiceOutcome.done;
      case VoiceAction.slower:
        controller.setSpeed(player.speed - amount / 100);
        return VoiceOutcome.done;
      case VoiceAction.normalSpeed:
        controller.setSpeed(1);
        return VoiceOutcome.done;
      default:
        break;
    }

    if (track == null) return VoiceOutcome.nothingPlaying;
    switch (action) {
      case VoiceAction.pause:
        controller.pause();
      case VoiceAction.resume:
        if (!player.isPlaying) controller.play();
      case VoiceAction.next:
        controller.next();
      case VoiceAction.previous:
        // From the start of the song, so it goes back a song right away
        // instead of only starting this one over
        controller.seek(Duration.zero).then((_) => controller.previous());
      case VoiceAction.restart:
        controller.seek(Duration.zero);
      case VoiceAction.forward:
        final to = controller.livePosition + Duration(seconds: amount);
        if (player.duration > Duration.zero && to >= player.duration) {
          controller.next();
        } else {
          controller.seek(to);
        }
      case VoiceAction.back:
        final to = controller.livePosition - Duration(seconds: amount);
        controller.seek(to.isNegative ? Duration.zero : to);
      case VoiceAction.like:
        if (!_ref.read(libraryControllerProvider).isTrackLiked(track)) {
          _ref.read(libraryControllerProvider.notifier).toggleLikeTrack(track);
        }
      case VoiceAction.repeatSong:
        controller.setRepeatMode(PlaybackRepeatMode.one);
      case VoiceAction.sleepTimer:
        controller.setSleepTimer(Duration(minutes: amount));
      default:
        break;
    }
    return VoiceOutcome.done;
  }

  VoiceOutcome _play(VoiceCommand command) {
    final library = _ref.read(libraryControllerProvider);
    final player = _ref.read(audioPlayerProvider);
    final controller = _ref.read(audioPlayerProvider.notifier);
    final playlistId = command.playlistId;
    final playlist = playlistId == null
        ? library.likedTracks
        : library.playlists
                  .where((p) => p.id == playlistId)
                  .firstOrNull
                  ?.tracks ??
              const <MusicTrack>[];

    // Its own lyrics may contain the phrase: don't start the song over
    bool isPlaying(MusicTrack track) =>
        player.isPlaying && player.currentTrack?.id == track.id;

    if (command.songs.length == 1) {
      // The song still plays if it was removed from the playlist since
      final current = playlist
          .where((t) => t.id == command.songs.single.id)
          .firstOrNull;
      final track = current ?? command.songs.single;
      if (isPlaying(track)) return VoiceOutcome.alreadyPlaying;
      final goOn = current != null && state.continuePlaylist;
      controller.playTrack(
        track,
        newQueue: goOn ? playlist : [track],
        source: goOn ? command.playlistSource : null,
      );
      return VoiceOutcome.played;
    }

    final tracks = command.isPlaylist ? playlist : command.songs;
    final source = command.isPlaylist ? command.playlistSource : null;
    final first = library.withoutHidden(tracks).firstOrNull;
    if (first == null) return VoiceOutcome.nothingToPlay;
    final sameQueue = command.isPlaylist
        ? player.source == source
        : listEquals(player.queue, tracks);
    if (!command.shuffle && sameQueue && isPlaying(first)) {
      return VoiceOutcome.alreadyPlaying;
    }
    controller.playAll(tracks, source: source, shuffle: command.shuffle);
    return VoiceOutcome.played;
  }

  @override
  void dispose() {
    _recognizer.stop();
    super.dispose();
  }
}

final voiceRecognizerProvider = Provider((ref) => VoiceRecognizer());

final voiceCommandsProvider =
    StateNotifierProvider<VoiceCommandsController, VoiceCommandsState>(
      (ref) => VoiceCommandsController(ref, ref.read(voiceRecognizerProvider)),
    );
