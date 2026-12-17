import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:ascent_core/presentation/ui.dart';

import '../../../application/voice_action.dart';
import '../../../application/voice_commands_controller.dart';
import 'settings_dialog.dart';
import 'voice_commands_settings.dart';

/// The cover of Liked songs, which has no picture of its own.
class LikedSongsCover extends StatelessWidget {
  final double size;

  const LikedSongsCover({super.key, required this.size});

  @override
  Widget build(BuildContext context) =>
      IconCover(icon: LucideIcons.heart, color: AppConstants.liked, size: size);
}

/// The icon of a playback control, the size of a cover.
class VoiceActionIcon extends StatelessWidget {
  final VoiceAction action;
  final double size;

  const VoiceActionIcon({super.key, required this.action, required this.size});

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: Colors.white.withOpacity(0.07),
      shape: BoxShape.circle,
    ),
    child: Icon(
      switch (action) {
        VoiceAction.pause => LucideIcons.pause,
        VoiceAction.resume => LucideIcons.play,
        VoiceAction.next => LucideIcons.skipForward,
        VoiceAction.previous => LucideIcons.skipBack,
        VoiceAction.restart => LucideIcons.rotateCcw,
        VoiceAction.forward => LucideIcons.fastForward,
        VoiceAction.back => LucideIcons.rewind,
        VoiceAction.volumeUp => LucideIcons.volume2,
        VoiceAction.volumeDown => LucideIcons.volume1,
        VoiceAction.volumeSet => LucideIcons.slidersHorizontal,
        VoiceAction.mute => LucideIcons.volumeX,
        VoiceAction.unmute => LucideIcons.volume2,
        VoiceAction.like => LucideIcons.heart,
        VoiceAction.shuffle => LucideIcons.shuffle,
        VoiceAction.repeatSong => LucideIcons.repeat1,
        VoiceAction.repeatOff => LucideIcons.repeat,
        VoiceAction.faster => LucideIcons.rabbit,
        VoiceAction.slower => LucideIcons.turtle,
        VoiceAction.normalSpeed => LucideIcons.gauge,
        VoiceAction.sleepTimer => LucideIcons.moon,
      },
      size: size * 0.4,
      color: AppConstants.textPrimary,
    ),
  );
}

enum _Mode { songs, playlist, action }

/// Adds or edits a voice command: a phrase, and the songs or playlist it
/// plays or the playback control it works.
class VoiceCommandDialog extends ConsumerStatefulWidget {
  final VoiceCommand? command;

  const VoiceCommandDialog({super.key, this.command});

  static Future<void> show(BuildContext context, {VoiceCommand? command}) =>
      showDialog(
        context: context,
        builder: (_) => VoiceCommandDialog(command: command),
      );

  @override
  ConsumerState<VoiceCommandDialog> createState() => _VoiceCommandDialogState();
}

/// A song and the playlist it was picked from (null: Liked songs).
typedef _Song = ({MusicTrack track, String? playlistId});

class _VoiceCommandDialogState extends ConsumerState<VoiceCommandDialog> {
  static const _all = 'all';
  static const _liked = 'liked';

  late final _phrase = TextEditingController(text: widget.command?.phrase);
  final _search = TextEditingController();

  late _Mode _mode = switch (widget.command) {
    VoiceCommand(action: _?) => _Mode.action,
    VoiceCommand(isPlaylist: true) => _Mode.playlist,
    _ => _Mode.songs,
  };

  late VoiceAction? _action = widget.command?.action;
  late final _amount = TextEditingController(
    text: widget.command?.action?.unit == null
        ? ''
        : '${widget.command!.amount}',
  );

  /// The phrase filled in for the picked action. It follows the action until
  /// the user types their own.
  late String _suggestion =
      widget.command?.action?.suggestedPhrase(widget.command!.amount) ?? '';

  /// The picked songs, in playing order.
  late final List<_Song> _queue = [
    for (final t in widget.command?.songs ?? const <MusicTrack>[])
      (track: t, playlistId: widget.command?.playlistId),
  ];

  /// [_liked] or a playlist's id; null until one is picked.
  late String? _playlist = widget.command?.isPlaylist ?? false
      ? widget.command?.playlistId ?? _liked
      : null;
  late bool _shuffle = widget.command?.shuffle ?? false;

  /// Which songs are listed: [_all], [_liked] or a playlist's id.
  String _source = _all;
  String? _error;

  @override
  void dispose() {
    _phrase.dispose();
    _amount.dispose();
    _search.dispose();
    super.dispose();
  }

  bool _matches(String text) {
    final lower = text.toLowerCase();
    return _search.text.toLowerCase().split(' ').every(lower.contains);
  }

  List<_Song> _songs(LibraryState library) {
    final seen = <String>{};
    return [
      for (final song in <_Song>[
        if (_source == _all || _source == _liked)
          for (final t in library.likedTracks) (track: t, playlistId: null),
        for (final p in library.sortedPlaylists)
          if (_source == _all || _source == p.id)
            for (final t in p.tracks) (track: t, playlistId: p.id),
      ])
        if (_matches(
              '${song.track.title} ${song.track.artist} ${song.track.album}',
            ) &&
            seen.add(song.track.id))
          song,
    ];
  }

  void _toggle(_Song song) => setState(() {
    _error = null;
    final at = _queue.indexWhere((s) => s.track.id == song.track.id);
    at < 0 ? _queue.add(song) : _queue.removeAt(at);
  });

  void _pickAction(VoiceAction action) {
    _action = action;
    _setAmount(action.defaultAmount);
  }

  void _setAmount(int amount) {
    _amount.text = _action?.unit == null ? '' : '$amount';
    _amountChanged();
  }

  void _amountChanged() => setState(() {
    _error = null;
    final amount = int.tryParse(_amount.text);
    if (_action?.unit != null && amount == null) return;
    final suggestion = _action!.suggestedPhrase(amount ?? 0);
    final typed = _phrase.text.trim();
    if (typed.isEmpty || typed == _suggestion) _phrase.text = suggestion;
    _suggestion = suggestion;
  });

  String? get _amountProblem {
    final unit = _action?.unit;
    if (unit == null) return null;
    final amount = int.tryParse(_amount.text);
    if (amount != null && amount >= unit.min && amount <= unit.max) return null;
    return 'Pick a number from ${unit.min} to ${unit.max}.';
  }

  void _save() {
    final controller = ref.read(voiceCommandsProvider.notifier);
    final error =
        controller.phraseProblem(_phrase.text, id: widget.command?.id) ??
        switch (_mode) {
          _Mode.songs when _queue.isEmpty => 'Pick at least one song.',
          _Mode.playlist when _playlist == null => 'Pick the playlist to play.',
          _Mode.action when _action == null => 'Pick what it should do.',
          _Mode.action => _amountProblem,
          _ => null,
        };
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    controller.saveCommand(
      id: widget.command?.id,
      phrase: _phrase.text,
      action: _mode == _Mode.action ? _action : null,
      amount: _mode == _Mode.action ? int.tryParse(_amount.text) ?? 0 : 0,
      songs: _mode == _Mode.songs
          ? [for (final s in _queue) s.track]
          : const [],
      playlistId: switch (_mode) {
        _Mode.songs => _queue.first.playlistId,
        _Mode.playlist when _playlist != _liked => _playlist,
        _ => null,
      },
      shuffle: _shuffle && _canShuffle,
    );
    Navigator.of(context).pop();
  }

  bool get _canShuffle =>
      _mode == _Mode.playlist || (_mode == _Mode.songs && _queue.length > 1);

  void _setMode(_Mode mode) => setState(() {
    _mode = mode;
    _search.clear();
    _error = null;
  });

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(libraryControllerProvider);
    final height = (MediaQuery.sizeOf(context).height - 80).clamp(440.0, 720.0);
    return AppearanceDialog(
      child: SizedBox(
        width: 780,
        height: height,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 18, 24, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.command == null
                          ? 'New voice command'
                          : 'Edit voice command',
                      style: const TextStyle(
                        fontSize: AppFont.title,
                        fontWeight: FontWeight.w600,
                        color: AppConstants.textPrimary,
                      ),
                    ),
                  ),
                  IconAction(
                    icon: LucideIcons.x,
                    size: 16,
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              const _Label('When I say'),
              _Field(
                controller: _phrase,
                hint: 'Gym time',
                autofocus: true,
                onChanged: (_) => setState(() => _error = null),
                onSubmitted: (_) => _save(),
              ),
              const SizedBox(height: 6),
              if (_isOneWord)
                Text(
                  'Single words are easily misheard: "because" sounds like '
                  '"pause". Two or more words are safer.',
                  style: _hint.copyWith(color: AppConstants.warning),
                )
              else
                const Text(
                  'Two to four words that you don\'t say by accident work best. '
                  'Say the phrase on its own, with a short pause before it.',
                  style: _hint,
                ),
              const SizedBox(height: 16),
              const _Label('Do this'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (mode, label) in const [
                    (_Mode.songs, 'Play songs'),
                    (_Mode.playlist, 'Play a playlist or Liked songs'),
                    (_Mode.action, 'Control playback'),
                  ])
                    SettingsChip(
                      label: label,
                      selected: _mode == mode,
                      onTap: () => _setMode(mode),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: switch (_mode) {
                  _Mode.playlist => _buildPlaylists(library),
                  _Mode.songs => _buildSplit(
                    _buildSongs(library),
                    _buildQueue(),
                  ),
                  _Mode.action => _buildSplit(_buildActions(), _buildAmount()),
                },
              ),
              const SizedBox(height: 14),
              _buildFooter(),
            ],
          ),
        ),
      ),
    );
  }

  bool get _isOneWord {
    final phrase = VoiceCommandsController.cleanPhrase(_phrase.text);
    return phrase.isNotEmpty && !phrase.contains(' ');
  }

  Widget _buildSplit(Widget left, Widget right) => Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(flex: 3, child: left),
      const SizedBox(width: 16),
      Expanded(flex: 2, child: right),
    ],
  );

  Widget _buildActions() => ListView.builder(
    itemCount: VoiceAction.values.length,
    itemExtent: 48,
    itemBuilder: (context, i) {
      final action = VoiceAction.values[i];
      return _PickRow(
        cover: VoiceActionIcon(action: action, size: 34),
        title: action.label,
        selected: action == _action,
        trailing: action == _action ? const _Check() : null,
        onTap: () => _pickAction(action),
      );
    },
  );

  /// How much the picked action does.
  Widget _buildAmount() {
    final action = _action;
    final unit = action?.unit;
    return _SidePanel(
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(action?.label ?? 'Playback control', style: _labelStyle),
            const SizedBox(height: 4),
            Text(switch (action) {
              null => 'Pick what the phrase should do.',
              VoiceAction.forward =>
                'Jumps ahead in the song. Near the end it goes to the next '
                    'song.',
              VoiceAction.back => 'Jumps back in the song.',
              VoiceAction.volumeUp ||
              VoiceAction.volumeDown => 'Changes the app\'s volume by:',
              VoiceAction.volumeSet => 'Sets the app\'s volume to:',
              VoiceAction.faster ||
              VoiceAction.slower => 'Changes the playback speed by:',
              VoiceAction.sleepTimer => 'Stops the music after:',
              VoiceAction.unmute => 'Goes back to the volume from before.',
              _ => 'Nothing else to set.',
            }, style: _hint),
            if (unit != null) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  SizedBox(
                    width: 90,
                    child: _Field(
                      controller: _amount,
                      hint: '${action!.defaultAmount}',
                      digits: true,
                      onChanged: (_) => _amountChanged(),
                      onSubmitted: (_) => _save(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(unit.label, style: _labelStyle),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final preset in unit.presets)
                    SettingsChip(
                      label: '$preset',
                      selected: _amount.text == '$preset',
                      onTap: () => _setAmount(preset),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSongs(LibraryState library) {
    final songs = _songs(library);
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: SettingsDropdown(
                value: _source,
                items: {
                  _all: 'All saved songs',
                  _liked: 'Liked songs',
                  for (final p in library.sortedPlaylists) p.id: p.name,
                },
                onChanged: (value) => setState(() => _source = value),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: _buildSearch('Search songs')),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: songs.isEmpty
              ? _buildEmpty('songs', 'Like a song or add it to a playlist.')
              : ListView.builder(
                  itemCount: songs.length,
                  itemExtent: 52,
                  itemBuilder: (context, i) {
                    final track = songs[i].track;
                    final place = _queue.indexWhere(
                      (s) => s.track.id == track.id,
                    );
                    return _PickRow(
                      cover: Artwork(url: track.artUrl, size: 38),
                      title: track.title,
                      subtitle: track.artist,
                      selected: place >= 0,
                      trailing: place < 0
                          ? const Icon(
                              LucideIcons.plus,
                              size: 15,
                              color: AppConstants.textTertiary,
                            )
                          : _Place(place + 1),
                      onTap: () => _toggle(songs[i]),
                    );
                  },
                ),
        ),
      ],
    );
  }

  /// The picked songs; drag to change the order.
  Widget _buildQueue() {
    return _SidePanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _queue.isEmpty ? 'Queue' : 'Queue · ${songCount(_queue.length)}',
            style: _labelStyle,
          ),
          const SizedBox(height: 4),
          Text(
            _queue.length < 2
                ? 'Pick one song, or several to play in a row.'
                : _shuffle
                ? 'Plays in random order.'
                : 'Plays from top to bottom. Drag to reorder.',
            style: _hint,
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ReorderableListView.builder(
              buildDefaultDragHandles: false,
              itemCount: _queue.length,
              onReorder: (from, to) => setState(() {
                if (to > from) to -= 1;
                _queue.insert(to, _queue.removeAt(from));
              }),
              itemBuilder: (context, i) {
                final track = _queue[i].track;
                return ReorderableDragStartListener(
                  key: ValueKey('voice_queue_${track.id}'),
                  index: i,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.grab,
                    child: SizedBox(
                      height: 46,
                      child: Row(
                        children: [
                          _Place(i + 1),
                          const SizedBox(width: 10),
                          Expanded(child: _Titles(track.title, track.artist)),
                          IconAction(
                            icon: LucideIcons.x,
                            size: 14,
                            tooltip: 'Remove',
                            onPressed: () => _toggle(_queue[i]),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlaylists(LibraryState library) {
    final rows = [
      if (_matches('Liked songs'))
        (
          id: _liked,
          name: 'Liked songs',
          cover: const LikedSongsCover(size: 38) as Widget,
          count: library.likedTracks.length,
        ),
      for (final p in library.sortedPlaylists)
        if (_matches(p.name))
          (
            id: p.id,
            name: p.name,
            cover: Artwork(url: p.displayCoverUrl, size: 38),
            count: p.tracks.length,
          ),
    ];
    return Column(
      children: [
        _buildSearch('Search playlists'),
        const SizedBox(height: 8),
        Expanded(
          child: rows.isEmpty
              ? _buildEmpty('playlists', null)
              : ListView.builder(
                  itemCount: rows.length,
                  itemExtent: 52,
                  itemBuilder: (context, i) {
                    final row = rows[i];
                    return _PickRow(
                      cover: row.cover,
                      title: row.name,
                      subtitle: songCount(row.count),
                      selected: row.id == _playlist,
                      trailing: row.id == _playlist ? const _Check() : null,
                      onTap: () => setState(() {
                        _playlist = row.id;
                        _error = null;
                      }),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildSearch(String hint) => _Field(
    controller: _search,
    hint: hint,
    icon: LucideIcons.search,
    onChanged: (_) => setState(() {}),
  );

  Widget _buildEmpty(String what, String? advice) {
    final searching = _search.text.trim().isNotEmpty;
    return EmptyState(
      icon: LucideIcons.music,
      title: searching ? 'No $what found' : 'No $what here yet',
      message: searching ? null : advice,
    );
  }

  Widget _buildFooter() {
    return Row(
      children: [
        if (_canShuffle) ...[
          Switch(
            value: _shuffle,
            onChanged: (on) => setState(() => _shuffle = on),
          ),
          const SizedBox(width: 8),
          const Text('Shuffle', style: _labelStyle),
          const SizedBox(width: 16),
        ],
        Expanded(
          child: Text(
            _error ?? '',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: AppFont.caption,
              color: AppConstants.danger,
            ),
          ),
        ),
        const SizedBox(width: 12),
        PillButton(
          label: 'Cancel',
          onPressed: () => Navigator.of(context).pop(),
        ),
        const SizedBox(width: 8),
        PillButton(label: 'Save', primary: true, onPressed: _save),
      ],
    );
  }
}

const _labelStyle = TextStyle(
  fontSize: AppFont.caption,
  fontWeight: FontWeight.w600,
  color: AppConstants.textPrimary,
);

const _hint = TextStyle(
  fontSize: AppFont.small,
  height: 1.4,
  color: AppConstants.textTertiary,
);

class _SidePanel extends StatelessWidget {
  final Widget child;

  const _SidePanel({required this.child});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(12, 12, 6, 6),
    decoration: BoxDecoration(
      color: Colors.white.withOpacity(0.035),
      borderRadius: BorderRadius.circular(10),
    ),
    child: child,
  );
}

class _Check extends StatelessWidget {
  const _Check();

  @override
  Widget build(BuildContext context) =>
      const Icon(LucideIcons.check, size: 16, color: AppConstants.success);
}

class _Label extends StatelessWidget {
  final String text;

  const _Label(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: _labelStyle),
  );
}

class _Field extends StatelessWidget {
  final TextEditingController controller;
  final String hint;
  final IconData? icon;
  final bool autofocus;
  final bool digits;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  const _Field({
    required this.controller,
    required this.hint,
    this.icon,
    this.autofocus = false,
    this.digits = false,
    this.onChanged,
    this.onSubmitted,
  });

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    autofocus: autofocus,
    inputFormatters: [
      if (digits) ...[
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(3),
      ],
    ],
    onChanged: onChanged,
    onSubmitted: onSubmitted,
    style: const TextStyle(
      fontSize: AppFont.body,
      color: AppConstants.textPrimary,
    ),
    decoration: InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(color: AppConstants.textTertiary),
      prefixIcon: icon == null
          ? null
          : Icon(icon, size: 16, color: AppConstants.textSecondary),
      filled: true,
      fillColor: Colors.white.withOpacity(0.06),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide.none,
      ),
    ),
  );
}

/// A song's number in the queue.
class _Place extends StatelessWidget {
  final int number;

  const _Place(this.number);

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 22),
    height: 22,
    padding: const EdgeInsets.symmetric(horizontal: 5),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: AppConstants.textPrimary,
      borderRadius: BorderRadius.circular(11),
    ),
    child: Text(
      '$number',
      style: const TextStyle(
        fontSize: AppFont.micro,
        fontWeight: FontWeight.w700,
        color: AppConstants.background,
      ),
    ),
  );
}

class _Titles extends StatelessWidget {
  final String title;
  final String? subtitle;

  const _Titles(this.title, [this.subtitle]);

  @override
  Widget build(BuildContext context) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: AppFont.body,
          color: AppConstants.textPrimary,
        ),
      ),
      if (subtitle != null)
        Text(
          subtitle!,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: AppFont.small,
            color: AppConstants.textSecondary,
          ),
        ),
    ],
  );
}

class _PickRow extends StatelessWidget {
  final Widget cover;
  final String title;
  final String? subtitle;
  final bool selected;
  final Widget? trailing;
  final VoidCallback onTap;

  const _PickRow({
    required this.cover,
    required this.title,
    this.subtitle,
    required this.selected,
    required this.trailing,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Pressable(
    onPressed: onTap,
    label: subtitle == null ? title : '$title, $subtitle',
    radius: BorderRadius.circular(8),
    builder: (context, hovered) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: selected
            ? Colors.white.withOpacity(0.1)
            : (hovered ? AppConstants.hover : Colors.transparent),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          cover,
          const SizedBox(width: 12),
          Expanded(child: _Titles(title, subtitle)),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        ],
      ),
    ),
  );
}
