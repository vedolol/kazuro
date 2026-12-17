import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/application/appearance_controller.dart';
import 'package:ascent_core/application/listen_along_controller.dart';
import 'package:ascent_core/application/listening_stats.dart';
import 'package:ascent_core/application/offline_manager.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/presentation/appearance_settings.dart';
import 'package:ascent_core/presentation/stats_widgets.dart';
import 'package:ascent_core/presentation/ui.dart';

import '../pages/stats_page.dart';

Future<void> showPlaybackSettings(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const _PlaybackSettingsSheet(),
    );

class _PlaybackSettingsSheet extends ConsumerWidget {
  const _PlaybackSettingsSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(audioPlayerProvider);
    final offline = ref.watch(offlineManagerProvider);
    final stats = ref.watch(listeningStatsProvider);
    final guest = ref.watch(listenAlongProvider.select((s) => s.isGuest));
    final controller = ref.read(audioPlayerProvider.notifier);

    return AppearanceSurface(
      color: AppConstants.surfaceRaised,
      radiusScale: 1.4,
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.78,
        minChildSize: 0.45,
        maxChildSize: 0.94,
        builder: (context, scrollController) => ListView(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 30),
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Settings',
                    style: TextStyle(
                      fontSize: AppFont.headline,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(LucideIcons.x, size: 20),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const _SettingsSection(
              icon: LucideIcons.palette,
              title: 'Appearance',
              child: AppearanceSettingsPanel(mobile: true),
            ),
            const SizedBox(height: 14),
            _SettingsSection(
              icon: LucideIcons.chartNoAxesColumn,
              title: 'Listening stats',
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(
                  LucideIcons.sparkles,
                  color: AppConstants.textSecondary,
                ),
                title: const Text('Your listening'),
                subtitle: Text(
                  stats.isEmpty
                      ? 'No plays yet — stats update as you listen'
                      : [
                          '${stats.totalPlays} plays',
                          formatListeningDuration(stats.totalSeconds),
                          if (stats.currentStreak() > 0)
                            '${stats.currentStreak()}d streak',
                        ].join(' · '),
                ),
                trailing: const Icon(LucideIcons.chevronRight, size: 18),
                onTap: () {
                  final navigator = Navigator.of(context);
                  navigator.pop();
                  navigator.push(
                    MaterialPageRoute(builder: (_) => const StatsPage()),
                  );
                },
              ),
            ),
            const SizedBox(height: 14),
            _SettingsSection(
              icon: LucideIcons.audioLines,
              title: 'Playback',
              child: Column(
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Crossfade'),
                    subtitle: Text(
                      player.crossfadeSeconds == 0
                          ? 'Off'
                          : 'Fade between songs for ${player.crossfadeSeconds} seconds',
                    ),
                    value: player.crossfadeSeconds > 0,
                    onChanged: (on) =>
                        controller.setCrossfadeSeconds(on ? 5 : 0),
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
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Gapless transitions'),
                    subtitle: const Text(
                      'Start the next song before this one ends',
                    ),
                    value: player.gapless,
                    onChanged: controller.setGapless,
                  ),
                  Row(
                    children: [
                      const Text(
                        'Playback speed',
                        style: TextStyle(
                          fontSize: AppFont.body,
                          color: AppConstants.textPrimary,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '${player.speed.toStringAsFixed(2)}×',
                        style: const TextStyle(
                          fontSize: AppFont.caption,
                          color: AppConstants.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    min: 0.5,
                    max: 2.0,
                    divisions: 30,
                    value: player.speed.clamp(0.5, 2.0),
                    label: '${player.speed.toStringAsFixed(2)}×',
                    onChanged: guest ? null : controller.setSpeed,
                  ),
                  if (guest)
                    const Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'The host sets the playback speed in a listen along.',
                          style: TextStyle(
                            fontSize: AppFont.small,
                            color: AppConstants.textTertiary,
                          ),
                        ),
                      ),
                    ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Keep pitch'),
                    subtitle: const Text(
                      'Off: slow songs get deeper instead of sounding robotic',
                    ),
                    value: player.preservePitch,
                    onChanged: controller.setPreservePitch,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _SettingsSection(
              icon: LucideIcons.slidersHorizontal,
              title: 'Audio',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButtonFormField<AudioEqualizerPreset>(
                    value: player.equalizer,
                    decoration: const InputDecoration(
                      labelText: 'Equalizer',
                      isDense: true,
                    ),
                    items: [
                      for (final preset in AudioEqualizerPreset.values)
                        DropdownMenuItem(
                          value: preset,
                          child: Text(preset.label),
                        ),
                    ],
                    onChanged: (preset) {
                      if (preset != null) controller.setEqualizerPreset(preset);
                    },
                  ),
                  const SizedBox(height: 12),
                  _EqualizerBands(
                    gains: player.equalizerGains,
                    onChanged: controller.setEqualizerBand,
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Text(
                        'Bass boost',
                        style: TextStyle(
                          fontSize: AppFont.body,
                          color: AppConstants.textPrimary,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        player.bassBoost <= 0
                            ? 'Off'
                            : '${player.bassBoost.toStringAsFixed(0)} dB',
                        style: const TextStyle(
                          fontSize: AppFont.caption,
                          color: AppConstants.textSecondary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Switch(
                        value: player.bassBoost > 0,
                        onChanged: (_) => controller.toggleBassBoost(),
                      ),
                    ],
                  ),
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
            _SettingsSection(
              icon: LucideIcons.download,
              title: 'Offline',
              child: Column(
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(
                      LucideIcons.hardDrive,
                      color: AppConstants.textSecondary,
                    ),
                    title: Text(
                      '${offline.entries.length} downloads · ${_formatBytes(offline.totalBytes)}',
                    ),
                    trailing: offline.entries.isEmpty
                        ? null
                        : TextButton(
                            onPressed: () => ref
                                .read(offlineManagerProvider.notifier)
                                .clearAll(),
                            child: const Text('Clear'),
                          ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _formatBytes(int bytes) {
    if (bytes >= 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
    }
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(0)} MB';
    }
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }
}

class _SettingsSection extends ConsumerWidget {
  final IconData icon;
  final String title;
  final Widget child;

  const _SettingsSection({
    required this.icon,
    required this.title,
    required this.child,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(appearanceSettingsProvider);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 13, 16, 8),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.04),
        borderRadius: BorderRadius.circular(appearance.radius()),
        border: Border.all(color: AppConstants.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: AppConstants.textSecondary),
              const SizedBox(width: 9),
              Text(
                title,
                style: const TextStyle(
                  fontSize: AppFont.bodyLarge,
                  fontWeight: FontWeight.w700,
                  color: AppConstants.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          // Own Material so the list tiles' ink shows over the tint
          Material(type: MaterialType.transparency, child: child),
        ],
      ),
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
      height: 180,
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
                            enabledThumbRadius: 7,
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
