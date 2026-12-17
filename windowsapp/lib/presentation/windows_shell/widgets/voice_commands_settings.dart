import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/presentation/ui.dart';

import '../../../application/voice_commands_controller.dart';
import '../../../core/platform/voice_recognizer.dart';
import 'settings_dialog.dart';
import 'voice_command_dialog.dart';

const _caption = TextStyle(
  fontSize: AppFont.caption,
  height: 1.45,
  color: AppConstants.textSecondary,
);

/// The "Voice commands" tab in settings.
class VoiceCommandsSettings extends ConsumerStatefulWidget {
  const VoiceCommandsSettings({super.key});

  @override
  ConsumerState<VoiceCommandsSettings> createState() =>
      _VoiceCommandsSettingsState();
}

class _VoiceCommandsSettingsState extends ConsumerState<VoiceCommandsSettings> {
  late final VoiceCommandsController _controller;
  List<VoiceOption> _microphones = const [];
  List<VoiceOption> _recognizers = const [];

  @override
  void initState() {
    super.initState();
    _controller = ref.read(voiceCommandsProvider.notifier);
    _controller.showLevel(true);
    _loadOptions();
  }

  @override
  void dispose() {
    _controller.showLevel(false);
    super.dispose();
  }

  Future<void> _loadOptions() async {
    final options = await _controller.options();
    if (!mounted) return;
    setState(() {
      _microphones = options.microphones;
      _recognizers = options.recognizers;
    });
  }

  @override
  Widget build(BuildContext context) {
    final voice = ref.watch(voiceCommandsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsCard(
          icon: LucideIcons.mic,
          title: 'Voice commands',
          trailing: Switch(
            value: voice.enabled,
            onChanged: _controller.setEnabled,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Say a phrase to play music or control it (pause, skip, volume '
                'and more), any time the app is open, even minimized. Speech '
                'is recognized on this PC. Nothing is recorded or sent '
                'anywhere.',
                style: _caption,
              ),
              const SizedBox(height: 12),
              _Status(voice: voice),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _buildCommands(voice),
        const SizedBox(height: 14),
        _buildMicrophone(voice),
        const SizedBox(height: 14),
        SettingsCard(
          icon: LucideIcons.gauge,
          title: 'Sensitivity',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(switch (voice.sensitivity) {
                VoiceSensitivity.strict =>
                  'Only reacts to clearly spoken phrases. Pick this if '
                      'commands go off by accident.',
                VoiceSensitivity.balanced =>
                  'Works for most voices and microphones.',
                VoiceSensitivity.relaxed =>
                  'Reacts more easily, but similar-sounding words may set '
                      'off a command too.',
              }, style: _caption),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [
                  for (final value in VoiceSensitivity.values)
                    SettingsChip(
                      label: value.label,
                      selected: voice.sensitivity == value,
                      onTap: () => _controller.setSensitivity(value),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        SettingsCard(
          icon: LucideIcons.listMusic,
          title: 'Keep playing afterwards',
          trailing: Switch(
            value: voice.continuePlaylist,
            onChanged: _controller.setContinuePlaylist,
          ),
          child: const Text(
            'When a command plays a single song, go on with the playlist (or '
            'Liked songs) you picked it from.',
            style: _caption,
          ),
        ),
      ],
    );
  }

  Widget _buildCommands(VoiceCommandsState voice) {
    return SettingsCard(
      icon: LucideIcons.messageCircle,
      title: 'Your commands',
      trailing: PillButton(
        label: 'Add command',
        icon: LucideIcons.plus,
        primary: voice.commands.isEmpty,
        onPressed: () => VoiceCommandDialog.show(context),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (voice.commands.isEmpty)
            const Text(
              'No commands yet. Add one: type a phrase, then pick songs, a '
              'playlist or a playback control.',
              style: _caption,
            ),
          for (final command in voice.commands)
            _CommandRow(
              key: ValueKey(command.id),
              command: command,
              refused: voice.badPhrases.contains(command.id),
            ),
          // Offered until there's a first control
          if (!voice.commands.any((c) => c.action != null)) ...[
            const SizedBox(height: 12),
            PillButton(
              label: 'Add the usual playback controls',
              icon: LucideIcons.slidersHorizontal,
              onPressed: _controller.addStarters,
            ),
            const SizedBox(height: 8),
            const Text(
              'Pause, play, next, previous, skip and go back 5 seconds, volume '
              'up and down. You can change or delete each one.',
              style: _caption,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMicrophone(VoiceCommandsState voice) {
    return SettingsCard(
      icon: LucideIcons.audioLines,
      title: 'Microphone',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _OptionPicker(
            value: voice.microphone,
            options: _microphones,
            defaultLabel: 'Windows default microphone',
            missingLabel: 'Unplugged microphone (using the default)',
            onChanged: _controller.setMicrophone,
          ),
          const SizedBox(height: 12),
          ValueListenableBuilder(
            valueListenable: _controller.level,
            builder: (context, level, _) => ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(
                // Speech peaks are quiet in absolute terms
                value: (level * 2.5).clamp(0.0, 1.0),
                minHeight: 5,
                color: AppConstants.success,
                backgroundColor: Colors.white.withOpacity(0.08),
                semanticsLabel: 'Microphone level',
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            [
              if (voice.status == VoiceStatus.listening)
                'The bar moves when the microphone hears you.',
              if (voice.status == VoiceStatus.listening && voice.echoCancelled)
                'Music from your speakers is filtered out.',
              'Bluetooth headsets sound worse while their microphone is in '
                  'use, so pick another microphone if you can.',
            ].join(' '),
            style: _caption,
          ),
          if (_recognizers.length > 1) ...[
            const SizedBox(height: 14),
            const Text('Language', style: _caption),
            const SizedBox(height: 6),
            _OptionPicker(
              value: voice.recognizer,
              options: _recognizers,
              defaultLabel: 'Same as Windows',
              missingLabel: 'Removed language (using the default)',
              onChanged: _controller.setRecognizer,
            ),
          ] else if (_recognizers.length == 1) ...[
            const SizedBox(height: 8),
            Text(
              'Phrases are recognized in ${_recognizers.single.name}, the only '
              'speech language installed in Windows.',
              style: _caption,
            ),
          ],
        ],
      ),
    );
  }
}

/// What the microphone is doing, and the last phrase heard.
class _Status extends StatelessWidget {
  final VoiceCommandsState voice;

  const _Status({required this.voice});

  @override
  Widget build(BuildContext context) {
    final nothingToHear = !voice.commands.any((c) => c.enabled);
    final (text, color) = switch (voice.status) {
      _ when !voice.enabled => (
        'Off. The microphone is closed.',
        AppConstants.textTertiary,
      ),
      _ when nothingToHear => (
        'Add a command to start listening.',
        AppConstants.warning,
      ),
      VoiceStatus.off ||
      VoiceStatus.starting => ('Starting…', AppConstants.textSecondary),
      VoiceStatus.listening => ('Listening', AppConstants.success),
      VoiceStatus.noMicrophone => (
        'No microphone found. Plug one in and it starts by itself.',
        AppConstants.warning,
      ),
      VoiceStatus.noRecognizer => (
        'Windows speech recognition isn\'t installed. Add it in Windows '
            'Settings → Time & language → Speech.',
        AppConstants.danger,
      ),
      VoiceStatus.blocked => (
        'Windows blocks the microphone. Allow desktop apps to use it.',
        AppConstants.danger,
      ),
      VoiceStatus.error => (
        'The microphone didn\'t start. Check that Windows lets desktop apps '
            'use it. Trying again…',
        AppConstants.danger,
      ),
    };
    final heard = voice.lastHeard;
    final needsWindowsSettings =
        voice.enabled &&
        !nothingToHear &&
        (voice.status == VoiceStatus.blocked ||
            voice.status == VoiceStatus.error);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(shape: BoxShape.circle, color: color),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: TextStyle(fontSize: AppFont.caption, color: color),
              ),
            ),
          ],
        ),
        if (needsWindowsSettings) ...[
          const SizedBox(height: 10),
          PillButton(
            label: 'Open Windows microphone settings',
            icon: LucideIcons.settings,
            onPressed: () =>
                Process.run('explorer.exe', ['ms-settings:privacy-microphone']),
          ),
        ],
        if (voice.enabled && heard != null) ...[
          const SizedBox(height: 8),
          Text(switch (heard.outcome) {
            VoiceOutcome.played => 'Heard “${heard.phrase}” and played it.',
            VoiceOutcome.done => 'Heard “${heard.phrase}” and did it.',
            VoiceOutcome.nothingPlaying =>
              'Heard “${heard.phrase}”, but no song is playing.',
            VoiceOutcome.alreadyPlaying =>
              'Heard “${heard.phrase}”, but that\'s already playing.',
            VoiceOutcome.nothingToPlay =>
              'Heard “${heard.phrase}”, but there are no songs to play. Edit '
                  'the command and pick something else.',
            VoiceOutcome.unsure =>
              'Maybe heard “${heard.phrase}”, but wasn\'t sure. If that was '
                  'you, say it more clearly or raise the sensitivity.',
          }, style: _caption),
        ],
      ],
    );
  }
}

class _CommandRow extends ConsumerWidget {
  final VoiceCommand command;
  final bool refused;

  const _CommandRow({super.key, required this.command, required this.refused});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.read(voiceCommandsProvider.notifier);
    final playlistId = command.playlistId;
    final library = ref.watch(libraryControllerProvider);
    final playlist = library.playlists
        .where((p) => p.id == playlistId)
        .firstOrNull;
    final gone = playlistId != null && playlist == null;
    final from = playlistId == null
        ? 'Liked songs'
        : playlist?.name ?? 'Deleted playlist';
    final songs = command.songs;
    final action = command.action;
    final (text, problem) = switch (songs) {
      _ when refused => (
        'Windows can\'t recognize this phrase. Try other words.',
        true,
      ),
      _ when action != null => (action.describe(command.amount), false),
      [] when gone => ('This playlist was deleted. Pick another one.', true),
      [] => (
        '$from · ${songCount((playlist?.tracks ?? library.likedTracks).length)}',
        false,
      ),
      [final song] => ('${song.title} · ${song.artist} · $from', false),
      _ => (
        '${songCount(songs.length)} · ${songs.map((t) => t.title).join(', ')}',
        false,
      ),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Opacity(
            opacity: command.enabled ? 1 : 0.5,
            child: action != null
                ? VoiceActionIcon(action: action, size: 44)
                : command.isPlaylist && playlistId == null
                ? const LikedSongsCover(size: 44)
                : Artwork(
                    url: command.isPlaylist
                        ? playlist?.displayCoverUrl
                        : songs.first.artUrl,
                    size: 44,
                  ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '“${command.phrase}”',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppFont.body,
                    fontWeight: FontWeight.w600,
                    color: command.enabled
                        ? AppConstants.textPrimary
                        : AppConstants.textTertiary,
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    if (command.shuffle && !problem) ...[
                      const Icon(
                        LucideIcons.shuffle,
                        size: 12,
                        color: AppConstants.textSecondary,
                        semanticLabel: 'Shuffled',
                      ),
                      const SizedBox(width: 5),
                    ],
                    Expanded(
                      child: Text(
                        text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: AppFont.small,
                          color: problem
                              ? AppConstants.danger
                              : AppConstants.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          IconAction(
            icon: LucideIcons.pencil,
            size: 15,
            tooltip: 'Edit',
            onPressed: () => VoiceCommandDialog.show(context, command: command),
          ),
          IconAction(
            icon: LucideIcons.trash2,
            size: 15,
            tooltip: 'Delete',
            onPressed: () => controller.deleteCommand(command.id),
          ),
          const SizedBox(width: 4),
          Switch(
            value: command.enabled,
            onChanged: (on) => controller.setCommandEnabled(command.id, on),
          ),
        ],
      ),
    );
  }
}

class _OptionPicker extends StatelessWidget {
  final String value;
  final List<VoiceOption> options;
  final String defaultLabel;
  final String missingLabel;
  final ValueChanged<String> onChanged;

  const _OptionPicker({
    required this.value,
    required this.options,
    required this.defaultLabel,
    required this.missingLabel,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final items = {
      '': defaultLabel,
      for (final option in options) option.id: option.name,
    };
    items.putIfAbsent(value, () => missingLabel);
    return SettingsDropdown(value: value, items: items, onChanged: onChanged);
  }
}

/// A filled dropdown in the look of the settings window.
class SettingsDropdown extends StatelessWidget {
  final String value;

  /// Labels by value.
  final Map<String, String> items;
  final ValueChanged<String> onChanged;

  const SettingsDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.06),
        borderRadius: BorderRadius.circular(8),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          isExpanded: true,
          dropdownColor: AppConstants.surfaceRaised,
          icon: const Icon(
            LucideIcons.chevronDown,
            size: 16,
            color: AppConstants.textSecondary,
          ),
          style: TextStyle(
            fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily,
            fontSize: AppFont.caption,
            color: AppConstants.textPrimary,
          ),
          items: [
            for (final MapEntry(:key, value: label) in items.entries)
              DropdownMenuItem(
                value: key,
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (value) {
            if (value != null) onChanged(value);
          },
        ),
      ),
    );
  }
}
