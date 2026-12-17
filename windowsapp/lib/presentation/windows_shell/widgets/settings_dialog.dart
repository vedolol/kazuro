import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/application/listen_along_controller.dart';

import '../../../application/discord_presence_controller.dart';

import 'package:ascent_core/application/sync_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/presentation/appearance_settings.dart';
import 'package:ascent_core/presentation/kazuro_ui.dart';
import 'package:ascent_core/presentation/ui.dart';

import 'listening_stats_view.dart';
import 'voice_commands_settings.dart';

enum _SettingsTab {
  appearance,
  playback,
  audio,
  voice,
  sync,
  discord,
  listening,
  about,
}

/// Full-size settings window. Playback, audio shaping, voice commands, device
/// sync, Discord and listening stats live here.
class SettingsDialog extends ConsumerStatefulWidget {
  const SettingsDialog({super.key});

  static Future<void> show(BuildContext context) =>
      showDialog(context: context, builder: (_) => const SettingsDialog());

  @override
  ConsumerState<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends ConsumerState<SettingsDialog> {
  _SettingsTab _tab = _SettingsTab.playback;
  ({String code, DateTime expiresAt})? _code;
  Timer? _ticker;
  bool _busy = false;
  String? _error;
  bool _entering = false;
  final _codeCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    Future.microtask(
      () => ref.read(discordPresenceProvider.notifier).refreshAccounts(),
    );
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _showCode() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final code = await ref
          .read(syncControllerProvider.notifier)
          .createPairingCode();
      _ticker?.cancel();
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() {
          if (_code != null && DateTime.now().isAfter(_code!.expiresAt)) {
            _code = null;
          }
        });
      });
      setState(() => _code = code);
    } catch (_) {
      setState(
        () => _error =
            "Couldn't reach the sync service. Check your internet connection.",
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _join() async {
    final code = _codeCtrl.text.replaceAll(RegExp(r'\D'), '');
    if (code.length != 6) {
      setState(() => _error = 'The code has 6 digits.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await ref
        .read(syncControllerProvider.notifier)
        .joinWithCode(code);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
      if (error == null) {
        _entering = false;
        _codeCtrl.clear();
      }
    });
  }

  String get _title => switch (_tab) {
    _SettingsTab.appearance => 'Appearance',
    _SettingsTab.playback => 'Playback',
    _SettingsTab.audio => 'Audio',
    _SettingsTab.voice => 'Voice commands',
    _SettingsTab.sync => 'Devices',
    _SettingsTab.discord => 'Discord',
    _SettingsTab.listening => 'Listening stats',
    _SettingsTab.about => 'About Kazuro',
  };

  IconData get _icon => switch (_tab) {
    _SettingsTab.appearance => LucideIcons.palette,
    _SettingsTab.playback => LucideIcons.play,
    _SettingsTab.audio => LucideIcons.slidersHorizontal,
    _SettingsTab.voice => LucideIcons.mic,
    _SettingsTab.sync => LucideIcons.smartphone,
    _SettingsTab.discord => LucideIcons.messageCircle,
    _SettingsTab.listening => LucideIcons.chartNoAxesColumn,
    _SettingsTab.about => LucideIcons.info,
  };

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final width = (size.width - 80).clamp(780.0, 1000.0);
    final height = (size.height - 80).clamp(540.0, 740.0);
    final color = _tabColor(_tab);
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(30),
      elevation: 0,
      child: Container(
        width: width,
        height: height,
        clipBehavior: Clip.antiAlias,
        decoration: floatingDecoration(radius: 28)
            .copyWith(color: const Color(0xF20E0C16)),
        child: Stack(
          children: [
            // A glow in the colour of the open section
            Positioned(
              right: -160,
              top: -200,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 400),
                width: 520,
                height: 520,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [color.withOpacity(0.22), color.withOpacity(0)],
                  ),
                ),
              ),
            ),
            Row(
              children: [
                _Sidebar(
                  selected: _tab,
                  onSelected: (tab) => setState(() => _tab = tab),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(32, 26, 20, 18),
                        child: Row(
                          children: [
                            _IconBadge(icon: _icon, color: color, size: 40),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Text(
                                _title,
                                style: const TextStyle(
                                  fontSize: AppFont.headline,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.8,
                                  color: AppConstants.textPrimary,
                                ),
                              ),
                            ),
                            IconAction(
                              icon: LucideIcons.x,
                              size: 18,
                              tooltip: 'Close (Esc)',
                              onPressed: () => Navigator.of(context).pop(),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(32, 4, 32, 32),
                          child: switch (_tab) {
                            _SettingsTab.appearance =>
                              const AppearanceSettingsPanel(),
                            _SettingsTab.playback => _buildPlayback(),
                            _SettingsTab.audio => _buildAudio(),
                            _SettingsTab.voice => const VoiceCommandsSettings(),
                            _SettingsTab.sync => _buildSync(),
                            _SettingsTab.discord => _buildDiscord(),
                            _SettingsTab.listening =>
                              const ListeningStatsView(),
                            _SettingsTab.about => const _AboutPanel(),
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPlayback() {
    final player = ref.watch(audioPlayerProvider);
    final guest = ref.watch(listenAlongProvider.select((s) => s.isGuest));
    final controller = ref.read(audioPlayerProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsCard(
          icon: LucideIcons.gauge,
          title: 'Playback speed',
          trailing: Text(
            '${player.speed.toStringAsFixed(2)}×',
            style: const TextStyle(
              fontSize: AppFont.caption,
              color: AppConstants.textSecondary,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Slider(
                min: 0.5,
                max: 2,
                divisions: 30,
                value: player.speed.clamp(0.5, 2.0),
                label: '${player.speed.toStringAsFixed(2)}×',
                onChanged: guest ? null : controller.setSpeed,
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final speed in const [0.75, 1.0, 1.25, 1.5, 2.0])
                    SettingsChip(
                      label: speed == 1 ? '1×' : '$speed×',
                      selected: (player.speed - speed).abs() < 0.01,
                      onTap: guest ? null : () => controller.setSpeed(speed),
                    ),
                ],
              ),
              if (guest) ...[
                const SizedBox(height: 8),
                const Text(
                  'The host sets the playback speed in a listen along.',
                  style: TextStyle(
                    fontSize: AppFont.small,
                    color: AppConstants.textTertiary,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              const Text(
                'On keeps the voice in key. Off lets slow songs get deeper, which avoids the robotic stretching sound.',
                style: TextStyle(
                  fontSize: AppFont.caption,
                  height: 1.4,
                  color: AppConstants.textSecondary,
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Keep pitch',
                  style: TextStyle(
                    fontSize: AppFont.body,
                    color: AppConstants.textPrimary,
                  ),
                ),
                subtitle: const Text(
                  'Saved on this device. Toggling briefly reloads the current song.',
                  style: TextStyle(
                    fontSize: AppFont.caption,
                    height: 1.35,
                    color: AppConstants.textSecondary,
                  ),
                ),
                value: player.preservePitch,
                onChanged: controller.setPreservePitch,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        SettingsCard(
          icon: LucideIcons.audioLines,
          title: 'Crossfade',
          trailing: Switch(
            value: player.crossfadeSeconds > 0,
            onChanged: (on) => controller.setCrossfadeSeconds(on ? 5 : 0),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                player.crossfadeSeconds == 0
                    ? 'Songs switch instantly.'
                    : 'Fade between songs · ${player.crossfadeSeconds} seconds',
                style: const TextStyle(
                  fontSize: AppFont.caption,
                  height: 1.4,
                  color: AppConstants.textSecondary,
                ),
              ),
              if (player.crossfadeSeconds > 0)
                Slider(
                  min: 2,
                  max: 12,
                  divisions: 10,
                  label: '${player.crossfadeSeconds}s',
                  value: player.crossfadeSeconds.toDouble().clamp(2, 12),
                  onChanged: (value) =>
                      controller.setCrossfadeSeconds(value.round()),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        SettingsCard(
          icon: LucideIcons.sparkles,
          title: 'Autoplay',
          trailing: Switch(
            value: player.autoplay,
            onChanged: controller.setAutoplay,
          ),
          child: const Text(
            'Keep playing recommendations when a playlist or Liked songs ends.',
            style: TextStyle(
              fontSize: AppFont.caption,
              height: 1.4,
              color: AppConstants.textSecondary,
            ),
          ),
        ),
        const SizedBox(height: 14),
        SettingsCard(
          icon: LucideIcons.fastForward,
          title: 'Gapless transitions',
          trailing: Switch(
            value: player.gapless,
            onChanged: controller.setGapless,
          ),
          child: const Text(
            'Prefetches the next song and hands over just before the end. Best with steady internet or downloaded songs.',
            style: TextStyle(
              fontSize: AppFont.caption,
              height: 1.4,
              color: AppConstants.textSecondary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAudio() {
    final player = ref.watch(audioPlayerProvider);
    final controller = ref.read(audioPlayerProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsCard(
          icon: LucideIcons.slidersHorizontal,
          title: 'Equalizer',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Pick a preset or drag the bands to shape the sound.',
                style: TextStyle(
                  fontSize: AppFont.caption,
                  height: 1.4,
                  color: AppConstants.textSecondary,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final preset in AudioEqualizerPreset.values)
                    SettingsChip(
                      label: preset.label,
                      selected: player.equalizer == preset,
                      onTap: () => controller.setEqualizerPreset(preset),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              _EqualizerBands(
                gains: player.equalizerGains,
                onChanged: controller.setEqualizerBand,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        SettingsCard(
          icon: LucideIcons.flame,
          title: 'Bass boost',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                player.bassBoost <= 0
                    ? 'Off'
                    : '${player.bassBoost.toStringAsFixed(0)} dB',
                style: const TextStyle(
                  fontSize: AppFont.caption,
                  color: AppConstants.textSecondary,
                ),
              ),
              const SizedBox(width: 10),
              Switch(
                value: player.bassBoost > 0,
                onChanged: (_) => controller.toggleBassBoost(),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Hard sub-bass and kick punch with an anti-mud dip so lows hit '
                'clean and heavy.',
                style: TextStyle(
                  fontSize: AppFont.caption,
                  height: 1.4,
                  color: AppConstants.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Slider(
                min: 0,
                max: 12,
                divisions: 12,
                value: player.bassBoost,
                label: player.bassBoost <= 0
                    ? 'Off'
                    : '${player.bassBoost.toStringAsFixed(0)} dB',
                onChanged: controller.setBassBoost,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        SettingsCard(
          icon: LucideIcons.waves,
          title: 'Volume normalization',
          trailing: Switch(
            value: player.normalizeVolume,
            onChanged: controller.setNormalizeVolume,
          ),
          child: const Text(
            'Measures each song\'s loudness as it starts and evens out the '
            'volume between songs. Uses the converter (ffmpeg, fetched once '
            'if missing).',
            style: TextStyle(
              fontSize: AppFont.caption,
              height: 1.4,
              color: AppConstants.textSecondary,
            ),
          ),
        ),
        const SizedBox(height: 14),
        SettingsCard(
          icon: LucideIcons.scissors,
          title: 'Skip silence',
          trailing: Switch(
            value: player.trimSilence,
            onChanged: controller.setTrimSilence,
          ),
          child: const Text(
            'Skips silence at the start and end of songs, so the next one '
            'starts right away. Uses the converter (ffmpeg, fetched once if '
            'missing).',
            style: TextStyle(
              fontSize: AppFont.caption,
              height: 1.4,
              color: AppConstants.textSecondary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSync() {
    final sync = ref.watch(syncControllerProvider);
    return SettingsCard(
      icon: LucideIcons.smartphone,
      title: 'Link your devices',
      trailing: _StatusPill(status: sync.status),
      child: _buildSyncBody(sync),
    );
  }

  Widget _buildSyncBody(SyncState sync) {
    const body = TextStyle(
      fontSize: AppFont.caption,
      height: 1.5,
      color: AppConstants.textSecondary,
    );
    final code = _code;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          sync.isLinked
              ? 'Liked songs, playlists and hidden songs stay the same on all your linked devices.'
              : 'Link your phone to keep liked songs, playlists and hidden songs the same everywhere.',
          style: body,
        ),
        const SizedBox(height: 16),
        if (code != null) ...[
          Center(
            child: SelectableText(
              '${code.code.substring(0, 3)} ${code.code.substring(3)}',
              style: const TextStyle(
                fontSize: AppFont.hero,
                fontWeight: FontWeight.w700,
                letterSpacing: 5,
                color: AppConstants.textPrimary,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Center(
            child: Text(
              'On your phone: Library → Sync → Enter code. '
              'Valid for ${code.expiresAt.difference(DateTime.now()).inMinutes + 1} min.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: AppFont.small,
                color: AppConstants.textTertiary,
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        if (_entering) ...[
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _codeCtrl,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9 ]')),
                    LengthLimitingTextInputFormatter(7),
                  ],
                  style: const TextStyle(
                    fontSize: AppFont.title,
                    letterSpacing: 2,
                    color: AppConstants.textPrimary,
                  ),
                  decoration: InputDecoration(
                    hintText: '6-digit code',
                    isDense: true,
                    filled: true,
                    fillColor: Colors.white.withOpacity(0.06),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide.none,
                    ),
                  ),
                  onSubmitted: (_) => _join(),
                ),
              ),
              const SizedBox(width: 8),
              PillButton(
                label: 'Link',
                primary: true,
                onPressed: _busy ? () {} : _join,
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        if (_error != null) ...[
          Text(
            _error!,
            style: const TextStyle(
              fontSize: AppFont.caption,
              color: AppConstants.liked,
            ),
          ),
          const SizedBox(height: 10),
        ],
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (code == null)
              PillButton(
                label: sync.isLinked
                    ? 'Link another device'
                    : 'Show code for my phone',
                icon: LucideIcons.qrCode,
                primary: !sync.isLinked,
                onPressed: _busy ? () {} : _showCode,
              ),
            if (!_entering && code == null)
              PillButton(
                label: 'I have a code',
                icon: LucideIcons.keyRound,
                onPressed: () => setState(() {
                  _entering = true;
                  _error = null;
                }),
              ),
            if (sync.isLinked)
              PillButton(
                label: 'Unlink this PC',
                icon: LucideIcons.unlink,
                onPressed: () async {
                  await ref.read(syncControllerProvider.notifier).unlink();
                  if (mounted) setState(() => _code = null);
                },
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildDiscord() {
    final sync = ref.watch(syncControllerProvider);
    final discord = ref.watch(discordPresenceProvider);
    return SettingsCard(
      icon: LucideIcons.messageCircle,
      title: 'Discord status',
      trailing: Switch(
        value: discord.enabled && discord.status != DiscordStatus.notSetUp,
        onChanged: discord.status == DiscordStatus.notSetUp
            ? null
            : (value) =>
                  ref.read(discordPresenceProvider.notifier).setEnabled(value),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            switch (discord.status) {
              DiscordStatus.notSetUp => 'Not set up in this build yet.',
              DiscordStatus.off =>
                "Off. Discord won't show what you're listening to.",
              DiscordStatus.waitingForDiscord =>
                discord.detail != null
                    ? "Discord didn't accept the status: ${discord.detail}"
                    : 'Shows "Listening to …" with the song on Discord. Waiting for the Discord app.',
              DiscordStatus.active =>
                'Shows "Listening to …" with the song on Discord'
                    '${sync.isLinked ? ', including songs from your phone while this PC is on' : ''}.',
            },
            style: const TextStyle(
              fontSize: AppFont.caption,
              height: 1.45,
              color: AppConstants.textSecondary,
            ),
          ),
          if (discord.enabled && discord.accounts.length > 1) ...[
            const SizedBox(height: 14),
            const Text(
              'Show on these accounts',
              style: TextStyle(
                fontSize: AppFont.caption,
                fontWeight: FontWeight.w600,
                color: AppConstants.textPrimary,
              ),
            ),
            for (final account in discord.accounts)
              CheckboxListTile(
                value: account.selected,
                onChanged: (value) => ref
                    .read(discordPresenceProvider.notifier)
                    .setAccountSelected(account.username, value ?? false),
                title: Text(
                  account.username,
                  style: const TextStyle(
                    fontSize: AppFont.body,
                    color: AppConstants.textPrimary,
                  ),
                ),
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
              ),
          ] else if (discord.enabled && discord.accounts.length == 1) ...[
            const SizedBox(height: 8),
            Text(
              'Account: ${discord.accounts.single.username}',
              style: const TextStyle(
                fontSize: AppFont.caption,
                color: AppConstants.textTertiary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

Color _tabColor(_SettingsTab tab) => switch (tab) {
  _SettingsTab.appearance => AppConstants.brandPink,
  _SettingsTab.playback => AppConstants.brandViolet,
  _SettingsTab.audio => AppConstants.brandOrange,
  _SettingsTab.voice => AppConstants.success,
  _SettingsTab.sync => AppConstants.brandBlue,
  _SettingsTab.discord => const Color(0xFF5865F2),
  _SettingsTab.listening => const Color(0xFF14B8A6),
  _SettingsTab.about => AppConstants.textSecondary,
};

/// A rounded square in [color] with [icon]: marks each settings section.
class _IconBadge extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;

  const _IconBadge({required this.icon, required this.color, this.size = 30});

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(size * 0.32),
      color: color.withOpacity(0.18),
      border: Border.all(color: color.withOpacity(0.3)),
    ),
    child: Icon(icon, size: size * 0.5, color: color),
  );
}

class _Sidebar extends StatelessWidget {
  final _SettingsTab selected;
  final ValueChanged<_SettingsTab> onSelected;

  const _Sidebar({required this.selected, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    const groups = [
      (
        'App',
        [
          (_SettingsTab.appearance, LucideIcons.palette, 'Appearance'),
          (_SettingsTab.playback, LucideIcons.play, 'Playback'),
          (_SettingsTab.audio, LucideIcons.slidersHorizontal, 'Audio'),
          (_SettingsTab.voice, LucideIcons.mic, 'Voice commands'),
        ],
      ),
      (
        'Connections',
        [
          (_SettingsTab.sync, LucideIcons.smartphone, 'Devices'),
          (_SettingsTab.discord, LucideIcons.messageCircle, 'Discord'),
        ],
      ),
      (
        'You',
        [
          (
            _SettingsTab.listening,
            LucideIcons.chartNoAxesColumn,
            'Listening stats',
          ),
          (_SettingsTab.about, LucideIcons.info, 'About'),
        ],
      ),
    ];
    return Container(
      width: 236,
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.22),
        border: const Border(
          right: BorderSide(color: AppConstants.glassBorder),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(14, 24, 14, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(8, 0, 8, 22),
            child: Text('Settings', style: AppText.sectionTitle),
          ),
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (label, items) in groups) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
                      child: Text(label.toUpperCase(), style: AppText.overline),
                    ),
                    for (final (tab, icon, title) in items)
                      _SidebarItem(
                        icon: icon,
                        label: title,
                        color: _tabColor(tab),
                        selected: selected == tab,
                        onTap: () => onSelected(tab),
                      ),
                    const SizedBox(height: 12),
                  ],
                ],
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(8, 8, 8, 0),
            child: KazuroWordmark(size: 20),
          ),
        ],
      ),
    );
  }
}

class _SidebarItem extends StatefulWidget {
  final IconData icon;
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  const _SidebarItem({
    required this.icon,
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_SidebarItem> createState() => _SidebarItemState();
}

class _SidebarItemState extends State<_SidebarItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: widget.selected,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            height: 42,
            margin: const EdgeInsets.only(bottom: 2),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              color: widget.selected
                  ? AppConstants.glassStrong
                  : (_hovered ? AppConstants.glass : Colors.transparent),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: widget.selected
                    ? AppConstants.glassBorder
                    : Colors.transparent,
              ),
            ),
            child: Row(
              children: [
                _IconBadge(icon: widget.icon, color: widget.color),
                const SizedBox(width: 11),
                Text(
                  widget.label,
                  style: TextStyle(
                    fontSize: AppFont.body,
                    fontWeight: widget.selected
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: widget.selected || _hovered
                        ? AppConstants.textPrimary
                        : AppConstants.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The logo, the version and what Kazuro does and doesn't do with data.
class _AboutPanel extends StatelessWidget {
  const _AboutPanel();

  @override
  Widget build(BuildContext context) {
    const version = AppConstants.appVersion;
    Widget point(IconData icon, String title, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: AppConstants.textSecondary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: AppFont.body,
                    fontWeight: FontWeight.w600,
                    color: AppConstants.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(text, style: AppText.meta.copyWith(height: 1.45)),
              ],
            ),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GlassCard(
          padding: const EdgeInsets.all(28),
          child: Row(
            children: [
              const KazuroLogo(size: 88),
              const SizedBox(width: 24),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Kazuro', style: AppText.pageTitle),
                    const SizedBox(height: 4),
                    Text(
                      version.isEmpty
                          ? 'Development build'
                          : 'Version $version',
                      style: AppText.meta,
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'A free, open music player. Made with Flutter.',
                      style: TextStyle(
                        fontSize: AppFont.body,
                        color: AppConstants.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        point(
          LucideIcons.shieldCheck,
          'No accounts, no tracking',
          'No analytics and no sign-in. Your library, likes and listening '
              'stats stay on this PC.',
        ),
        point(
          LucideIcons.refreshCw,
          'Sync only when you link a device',
          'Linking sends your library to your other devices through the '
              'Kazuro server, and nowhere else.',
        ),
        point(
          LucideIcons.download,
          'Updates',
          'Kazuro checks the Kazuro server for a new version when it '
              'starts.',
        ),
      ],
    );
  }
}

/// A titled box of related settings.
class SettingsCard extends ConsumerWidget {
  final IconData icon;
  final String title;
  final Widget child;
  final Widget? trailing;

  const SettingsCard({
    super.key,
    required this.icon,
    required this.title,
    required this.child,
    this.trailing,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 18, 20),
      decoration: glassDecoration(radius: AppConstants.radiusCard + 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: AppConstants.textPrimary),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: AppFont.bodyLarge,
                    fontWeight: FontWeight.w700,
                    color: AppConstants.textPrimary,
                  ),
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

/// One choice out of a few.
class SettingsChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  const SettingsChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: onTap == null
          ? SystemMouseCursors.basic
          : SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          decoration: BoxDecoration(
            color: selected ? AppConstants.textPrimary : AppConstants.glass,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? Colors.transparent : AppConstants.glassBorder,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: AppFont.caption,
              fontWeight: FontWeight.w600,
              color: selected
                  ? AppConstants.background
                  : AppConstants.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  final SyncStatus status;

  const _StatusPill({required this.status});

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (status) {
      SyncStatus.notLinked => ('Not linked', AppConstants.textTertiary),
      SyncStatus.connecting => ('Connecting…', AppConstants.textSecondary),
      SyncStatus.connected => ('Synced', AppConstants.success),
      SyncStatus.offline => ('Offline, retrying', AppConstants.warning),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(shape: BoxShape.circle, color: color),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(fontSize: AppFont.small, color: color),
        ),
      ],
    );
  }
}

/// Ten vertical sliders, one per equalizer band.
class _EqualizerBands extends StatelessWidget {
  final List<double> gains;
  final void Function(int band, double gain) onChanged;

  const _EqualizerBands({required this.gains, required this.onChanged});

  static String _label(int hz) => hz >= 1000 ? '${hz ~/ 1000}k' : '$hz';

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 190,
      child: Row(
        children: [
          for (var i = 0; i < equalizerBands.length; i++)
            Expanded(
              child: Column(
                children: [
                  Text(
                    '${gains[i] > 0 ? '+' : ''}${gains[i].toStringAsFixed(0)}',
                    style: const TextStyle(
                      fontSize: AppFont.micro,
                      fontFeatures: [FontFeature.tabularFigures()],
                      color: AppConstants.textTertiary,
                    ),
                  ),
                  Expanded(
                    child: RotatedBox(
                      quarterTurns: 3,
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 3,
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 6,
                          ),
                          overlayShape: SliderComponentShape.noOverlay,
                        ),
                        child: Slider(
                          min: -equalizerRange,
                          max: equalizerRange,
                          value: gains[i].clamp(
                            -equalizerRange,
                            equalizerRange,
                          ),
                          onChanged: (v) =>
                              onChanged(i, (v * 2).roundToDouble() / 2),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _label(equalizerBands[i]),
                    style: const TextStyle(
                      fontSize: AppFont.micro,
                      color: AppConstants.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
