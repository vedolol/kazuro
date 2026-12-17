import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../application/audio_player_controller.dart';
import '../application/library_controller.dart';
import '../application/listening_stats.dart';
import '../core/constants/app_constants.dart';
import '../core/theme/dynamic_theme_provider.dart';
import '../domain/models/music_track.dart';
import 'ui.dart';

String formatListeningDuration(int seconds) {
  if (seconds <= 0) return '0m';
  if (seconds < 60) return '${seconds}s';
  final hours = seconds ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;
  if (hours > 0) {
    return minutes > 0 ? '${hours}h ${minutes}m' : '${hours}h';
  }
  return '${minutes}m';
}

String formatRelativeTime(DateTime dt, {DateTime? now}) {
  if (dt.millisecondsSinceEpoch <= 0) return '';
  final ref = now ?? DateTime.now();
  final diff = ref.difference(dt);
  if (diff.inSeconds < 60) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
  if (diff.inHours < 24 && dt.day == ref.day) return '${diff.inHours}h ago';
  final yesterday = DateTime(ref.year, ref.month, ref.day - 1);
  if (dt.year == yesterday.year &&
      dt.month == yesterday.month &&
      dt.day == yesterday.day) {
    return 'Yesterday';
  }
  if (diff.inDays < 7) return '${diff.inDays}d ago';
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${months[dt.month - 1]} ${dt.day}';
}

String formatShortDayDate(DateTime dt) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${months[dt.month - 1]} ${dt.day}';
}

String weekdayLetter(DateTime dt) {
  const letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
  return letters[dt.weekday - 1];
}

MusicTrack? findTrackInLibrary(WidgetRef ref, String trackId) {
  final lib = ref.read(libraryControllerProvider);
  for (final t in lib.recentlyPlayed) {
    if (t.id == trackId) return t;
  }
  for (final t in lib.likedTracks) {
    if (t.id == trackId) return t;
  }
  for (final p in lib.playlists) {
    for (final t in p.tracks) {
      if (t.id == trackId) return t;
    }
  }
  return null;
}

Color statsAccentColor(WidgetRef ref) {
  final theme = ref.watch(dynamicThemeProvider);
  if (theme.isExtracted && theme.accentColor != AppConstants.defaultAccent) {
    return theme.accentColor;
  }
  return AppConstants.info;
}

class StatsDeviceFilterBar extends ConsumerWidget {
  const StatsDeviceFilterBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final devices = ref.watch(statsDevicesProvider);
    final scope = ref.watch(statsScopeProvider);
    final accent = statsAccentColor(ref);

    final hasPhones = devices.any((d) => d.isPhone);
    final hasPcs = devices.any((d) => d.isPc);

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _FilterChip(
            icon: LucideIcons.layers,
            label: 'All devices',
            selected: scope == StatsScope.all,
            accent: accent,
            onTap: () => ref.read(statsScopeProvider.notifier).state =
                StatsScope.all,
          ),
          if (hasPhones) ...[
            const SizedBox(width: 8),
            _FilterChip(
              icon: LucideIcons.smartphone,
              label: 'Phone',
              selected: scope == StatsScope.phone,
              accent: accent,
              onTap: () => ref.read(statsScopeProvider.notifier).state =
                  StatsScope.phone,
            ),
          ],
          if (hasPcs) ...[
            const SizedBox(width: 8),
            _FilterChip(
              icon: LucideIcons.monitor,
              label: 'PC',
              selected: scope == StatsScope.pc,
              accent: accent,
              onTap: () => ref.read(statsScopeProvider.notifier).state =
                  StatsScope.pc,
            ),
          ],
          if (devices.length > 1)
            for (final d in devices) ...[
              const SizedBox(width: 8),
              _FilterChip(
                icon: d.isPhone ? LucideIcons.smartphone : LucideIcons.monitor,
                label: d.isCurrent ? '${d.name} (this)' : d.name,
                selected: scope == StatsScope.device(d.id),
                accent: accent,
                onTap: () => ref.read(statsScopeProvider.notifier).state =
                    StatsScope.device(d.id),
              ),
            ],
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  const _FilterChip({
    required this.icon,
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? accent.withOpacity(0.16) : AppConstants.surfaceRaised,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? accent.withOpacity(0.55) : AppConstants.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 14,
                color: selected ? accent : AppConstants.textSecondary,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: AppFont.small,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected
                      ? AppConstants.textPrimary
                      : AppConstants.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class StatsHeroCard extends ConsumerWidget {
  final TrackListeningStat popular;
  final int totalSeconds;
  final bool compact;

  const StatsHeroCard({
    super.key,
    required this.popular,
    required this.totalSeconds,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accent = statsAccentColor(ref);
    final share = totalSeconds > 0
        ? ((popular.seconds / totalSeconds) * 100).round().clamp(1, 100)
        : 0;
    final playable = findTrackInLibrary(ref, popular.id);

    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: playable == null
            ? null
            : () => ref.read(audioPlayerProvider.notifier).playTrack(playable),
        child: Container(
          padding: EdgeInsets.all(compact ? 16 : 20),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                accent.withOpacity(0.22),
                AppConstants.surfaceRaised,
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: accent.withOpacity(0.32)),
          ),
          child: Row(
            children: [
              Artwork(
                url: popular.artUrl,
                size: compact ? 80 : 94,
                radius: 10,
              ),
              SizedBox(width: compact ? 14 : 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withOpacity(0.2),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '#1 MOST PLAYED',
                            style: TextStyle(
                              fontSize: AppFont.micro,
                              letterSpacing: 1.0,
                              fontWeight: FontWeight.w700,
                              color: accent,
                            ),
                          ),
                        ),
                        if (share > 0)
                          Text(
                            '$share% of listening',
                            style: const TextStyle(
                              fontSize: AppFont.small,
                              color: AppConstants.textSecondary,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      popular.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: compact ? AppFont.heading : AppFont.headline,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.5,
                        color: AppConstants.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      popular.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: compact ? AppFont.body : AppFont.bodyLarge,
                        color: AppConstants.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${popular.plays} plays · ${formatListeningDuration(popular.seconds)} listened',
                            style: const TextStyle(
                              fontSize: AppFont.small,
                              color: AppConstants.textTertiary,
                            ),
                          ),
                        ),
                        if (playable != null)
                          Icon(
                            LucideIcons.play,
                            size: 16,
                            color: accent,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class StatsMetricGrid extends ConsumerWidget {
  final ListeningStats stats;
  final bool twoColumns;

  const StatsMetricGrid({
    super.key,
    required this.stats,
    this.twoColumns = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accent = statsAccentColor(ref);
    final streak = stats.currentStreak();
    final longest = stats.longestStreak;
    final avg = stats.averageTrackSeconds;

    final cards = [
      _MetricTile(
        icon: LucideIcons.clock3,
        accent: accent,
        value: formatListeningDuration(stats.totalSeconds),
        label: 'Listened',
        sublabel: stats.todaySeconds > 0
            ? 'Today: ${formatListeningDuration(stats.todaySeconds)}'
            : 'This week: ${formatListeningDuration(stats.weekSeconds)}',
      ),
      _MetricTile(
        icon: LucideIcons.play,
        accent: AppConstants.success,
        value: '${stats.totalPlays}',
        label: 'Total plays',
        sublabel: avg > 0 ? 'Avg ${formatListeningDuration(avg)}/play' : null,
      ),
      _MetricTile(
        icon: LucideIcons.flame,
        accent: AppConstants.warning,
        value: streak > 0 ? '${streak}d' : '0d',
        label: 'Streak',
        sublabel: longest > 0 ? 'Best: ${longest}d' : 'Play daily to start',
      ),
      _MetricTile(
        icon: LucideIcons.users,
        accent: AppConstants.violet,
        value: '${stats.uniqueArtists}',
        label: 'Artists',
        sublabel: '${stats.tracks.length} unique songs',
      ),
    ];

    if (twoColumns) {
      return Column(
        children: [
          Row(
            children: [
              Expanded(child: cards[0]),
              const SizedBox(width: 10),
              Expanded(child: cards[1]),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(child: cards[2]),
              const SizedBox(width: 10),
              Expanded(child: cards[3]),
            ],
          ),
        ],
      );
    }

    return Row(
      children: [
        for (var i = 0; i < cards.length; i++) ...[
          if (i > 0) const SizedBox(width: 10),
          Expanded(child: cards[i]),
        ],
      ],
    );
  }
}

class _MetricTile extends StatelessWidget {
  final IconData icon;
  final Color accent;
  final String value;
  final String label;
  final String? sublabel;

  const _MetricTile({
    required this.icon,
    required this.accent,
    required this.value,
    required this.label,
    this.sublabel,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 12),
      decoration: BoxDecoration(
        color: AppConstants.surfaceRaised,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppConstants.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: accent.withOpacity(0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 14, color: accent),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: AppFont.small,
                    color: AppConstants.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: AppFont.heading,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
              color: AppConstants.textPrimary,
            ),
          ),
          if (sublabel != null) ...[
            const SizedBox(height: 2),
            Text(
              sublabel!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: AppFont.micro,
                color: AppConstants.textTertiary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class StatsActivityChart extends ConsumerStatefulWidget {
  final ListeningStats stats;

  const StatsActivityChart({super.key, required this.stats});

  @override
  ConsumerState<StatsActivityChart> createState() => _StatsActivityChartState();
}

class _StatsActivityChartState extends ConsumerState<StatsActivityChart> {
  int? _selectedIndex;

  @override
  Widget build(BuildContext context) {
    final days = widget.stats.lastDays(14);
    final hasAny = days.any((d) => d.seconds > 0);
    final accent = statsAccentColor(ref);
    final peak = widget.stats.peakDay;
    final maxSeconds = days.fold<int>(
      0,
      (best, d) => d.seconds > best ? d.seconds : best,
    );

    final selected =
        _selectedIndex != null && _selectedIndex! >= 0 && _selectedIndex! < 14
        ? days[_selectedIndex!]
        : null;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppConstants.surfaceRaised,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppConstants.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                LucideIcons.calendarDays,
                size: 15,
                color: AppConstants.textSecondary,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Last 14 days',
                  style: TextStyle(
                    fontSize: AppFont.body,
                    fontWeight: FontWeight.w600,
                    color: AppConstants.textPrimary,
                  ),
                ),
              ),
              Text(
                selected != null
                    ? '${formatShortDayDate(selected.date)}: ${formatListeningDuration(selected.seconds)}'
                    : 'Week: ${formatListeningDuration(widget.stats.weekSeconds)}',
                style: TextStyle(
                  fontSize: AppFont.small,
                  fontWeight: selected != null ? FontWeight.w600 : null,
                  color: selected != null ? accent : AppConstants.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (!hasAny)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 18),
              child: Text(
                'Daily activity will fill in as you listen.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AppFont.small,
                  color: AppConstants.textTertiary,
                ),
              ),
            )
          else
            SizedBox(
              height: 98,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < days.length; i++)
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() {
                          _selectedIndex = _selectedIndex == i ? null : i;
                        }),
                        child: Tooltip(
                          message:
                              '${formatShortDayDate(days[i].date)}: ${formatListeningDuration(days[i].seconds)}',
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Expanded(
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child: FractionallySizedBox(
                                    heightFactor: maxSeconds <= 0
                                        ? 0.06
                                        : (days[i].seconds / maxSeconds).clamp(
                                            days[i].seconds > 0 ? 0.1 : 0.05,
                                            1.0,
                                          ),
                                    child: Container(
                                      margin: const EdgeInsets.symmetric(
                                        horizontal: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: _barColor(
                                          index: i,
                                          day: days[i],
                                          maxSeconds: maxSeconds,
                                          accent: accent,
                                        ),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                weekdayLetter(days[i].date),
                                style: TextStyle(
                                  fontSize: AppFont.micro,
                                  fontWeight: i == days.length - 1
                                      ? FontWeight.w700
                                      : FontWeight.w400,
                                  color: i == days.length - 1
                                      ? AppConstants.textPrimary
                                      : AppConstants.textTertiary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          if (peak != null) ...[
            const SizedBox(height: 10),
            Text(
              'Peak day: ${formatShortDayDate(peak.date)} (${formatListeningDuration(peak.seconds)})',
              style: const TextStyle(
                fontSize: AppFont.micro,
                color: AppConstants.textTertiary,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Color _barColor({
    required int index,
    required ListeningDayStat day,
    required int maxSeconds,
    required Color accent,
  }) {
    if (_selectedIndex == index) return accent;
    if (day.seconds <= 0) return AppConstants.border;
    if (index == 13 || day.seconds == maxSeconds) return accent;
    return accent.withOpacity(0.45);
  }
}

class StatsTimeOfDayCard extends ConsumerWidget {
  final ListeningStats stats;

  const StatsTimeOfDayCard({super.key, required this.stats});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tod = stats.timeOfDay;
    if (tod.isEmpty) return const SizedBox.shrink();

    final buckets = [
      (
        label: 'Morning',
        hours: '5–12',
        seconds: tod.morningSeconds,
        color: AppConstants.warning,
      ),
      (
        label: 'Afternoon',
        hours: '12–17',
        seconds: tod.afternoonSeconds,
        color: AppConstants.info,
      ),
      (
        label: 'Evening',
        hours: '17–22',
        seconds: tod.eveningSeconds,
        color: AppConstants.violet,
      ),
      (
        label: 'Night',
        hours: '22–5',
        seconds: tod.nightSeconds,
        color: AppConstants.liked,
      ),
    ];

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppConstants.surfaceRaised,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppConstants.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                LucideIcons.clock,
                size: 15,
                color: AppConstants.textSecondary,
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Listening clock',
                  style: TextStyle(
                    fontSize: AppFont.body,
                    fontWeight: FontWeight.w600,
                    color: AppConstants.textPrimary,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppConstants.hover,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: AppConstants.border),
                ),
                child: Text(
                  tod.persona,
                  style: const TextStyle(
                    fontSize: AppFont.micro,
                    fontWeight: FontWeight.w600,
                    color: AppConstants.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              height: 10,
              child: Row(
                children: [
                  for (final b in buckets)
                    if (b.seconds > 0)
                      Expanded(
                        flex: b.seconds,
                        child: Container(color: b.color),
                      ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 14,
            runSpacing: 8,
            children: [
              for (final b in buckets)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: b.color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${b.label} · ${((b.seconds / tod.totalSeconds) * 100).round()}%',
                      style: const TextStyle(
                        fontSize: AppFont.small,
                        color: AppConstants.textSecondary,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class StatsDeviceBreakdownCard extends ConsumerWidget {
  const StatsDeviceBreakdownCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final devices = ref.watch(statsDevicesProvider);
    final scope = ref.watch(statsScopeProvider);
    if (devices.length <= 1 || scope != StatsScope.all) {
      return const SizedBox.shrink();
    }

    final totalSec = devices.fold<int>(0, (s, d) => s + d.stats.totalSeconds);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppConstants.surfaceRaised,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppConstants.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(
                LucideIcons.laptop,
                size: 15,
                color: AppConstants.textSecondary,
              ),
              SizedBox(width: 8),
              Text(
                'By device',
                style: TextStyle(
                  fontSize: AppFont.body,
                  fontWeight: FontWeight.w600,
                  color: AppConstants.textPrimary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (final d in devices)
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => ref.read(statsScopeProvider.notifier).state =
                  StatsScope.device(d.id),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                child: Row(
                  children: [
                    Icon(
                      d.isPhone ? LucideIcons.smartphone : LucideIcons.monitor,
                      size: 15,
                      color: AppConstants.textSecondary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            d.isCurrent ? '${d.name} (this device)' : d.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: AppFont.small,
                              fontWeight: FontWeight.w500,
                              color: AppConstants.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(3),
                            child: LinearProgressIndicator(
                              value: totalSec > 0
                                  ? (d.stats.totalSeconds / totalSec).clamp(
                                      0.02,
                                      1.0,
                                    )
                                  : 0,
                              minHeight: 4,
                              backgroundColor: AppConstants.border,
                              valueColor: AlwaysStoppedAnimation(
                                d.isPhone ? AppConstants.info : AppConstants.violet,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      '${d.stats.totalPlays}× · ${formatListeningDuration(d.stats.totalSeconds)}',
                      style: const TextStyle(
                        fontSize: AppFont.small,
                        color: AppConstants.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class StatsSortToggle extends StatelessWidget {
  final StatsSortMode mode;
  final ValueChanged<StatsSortMode> onChanged;

  const StatsSortToggle({
    super.key,
    required this.mode,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: AppConstants.surfaceRaised,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppConstants.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _SortButton(
            label: 'Plays',
            selected: mode == StatsSortMode.plays,
            onTap: () => onChanged(StatsSortMode.plays),
          ),
          _SortButton(
            label: 'Time',
            selected: mode == StatsSortMode.time,
            onTap: () => onChanged(StatsSortMode.time),
          ),
        ],
      ),
    );
  }
}

class _SortButton extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SortButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? AppConstants.hover : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: AppFont.micro,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected
                ? AppConstants.textPrimary
                : AppConstants.textTertiary,
          ),
        ),
      ),
    );
  }
}

class StatsSongRow extends ConsumerWidget {
  final int index;
  final TrackListeningStat stat;
  final double ratio;
  final StatsSortMode sortMode;

  const StatsSongRow({
    super.key,
    required this.index,
    required this.stat,
    required this.ratio,
    required this.sortMode,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accent = statsAccentColor(ref);
    final playable = findTrackInLibrary(ref, stat.id);
    final metricText = sortMode == StatsSortMode.time
        ? '${formatListeningDuration(stat.seconds)} · ${stat.plays}×'
        : '${stat.plays}× · ${formatListeningDuration(stat.seconds)}';

    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: playable == null
            ? null
            : () => ref.read(audioPlayerProvider.notifier).playTrack(playable),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
          child: Column(
            children: [
              Row(
                children: [
                  SizedBox(
                    width: 24,
                    child: Text(
                      '$index',
                      style: TextStyle(
                        fontSize: AppFont.small,
                        fontWeight: index <= 3
                            ? FontWeight.w700
                            : FontWeight.w400,
                        color: index <= 3 ? accent : AppConstants.textTertiary,
                      ),
                    ),
                  ),
                  Artwork(url: stat.artUrl, size: 42, radius: 5),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          stat.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: AppFont.body,
                            fontWeight: FontWeight.w500,
                            color: AppConstants.textPrimary,
                          ),
                        ),
                        Text(
                          stat.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: AppFont.small,
                            color: AppConstants.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    metricText,
                    style: const TextStyle(
                      fontSize: AppFont.small,
                      color: AppConstants.textTertiary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Padding(
                padding: const EdgeInsets.only(left: 24),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  child: LinearProgressIndicator(
                    value: ratio.clamp(0.02, 1.0),
                    minHeight: 2.5,
                    backgroundColor: AppConstants.border,
                    valueColor: AlwaysStoppedAnimation(accent.withOpacity(0.65)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class StatsArtistRow extends ConsumerWidget {
  final int index;
  final ArtistListeningStat stat;
  final double ratio;
  final StatsSortMode sortMode;

  const StatsArtistRow({
    super.key,
    required this.index,
    required this.stat,
    required this.ratio,
    required this.sortMode,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accent = statsAccentColor(ref);
    final metricText = sortMode == StatsSortMode.time
        ? '${formatListeningDuration(stat.seconds)} · ${stat.plays}×'
        : '${stat.plays}× · ${formatListeningDuration(stat.seconds)}';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      child: Column(
        children: [
          Row(
            children: [
              SizedBox(
                width: 24,
                child: Text(
                  '$index',
                  style: TextStyle(
                    fontSize: AppFont.small,
                    fontWeight: index <= 3 ? FontWeight.w700 : FontWeight.w400,
                    color: index <= 3 ? accent : AppConstants.textTertiary,
                  ),
                ),
              ),
              Artwork(url: stat.artUrl, size: 36, radius: 18),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      stat.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: AppFont.body,
                        fontWeight: FontWeight.w500,
                        color: AppConstants.textPrimary,
                      ),
                    ),
                    Text(
                      songCount(stat.trackCount),
                      style: const TextStyle(
                        fontSize: AppFont.micro,
                        color: AppConstants.textTertiary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                metricText,
                style: const TextStyle(
                  fontSize: AppFont.small,
                  color: AppConstants.textTertiary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Padding(
            padding: const EdgeInsets.only(left: 24),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: ratio.clamp(0.02, 1.0),
                minHeight: 2.5,
                backgroundColor: AppConstants.border,
                valueColor: AlwaysStoppedAnimation(
                  AppConstants.violet.withOpacity(0.7),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class StatsRecentRow extends ConsumerWidget {
  final TrackListeningStat stat;

  const StatsRecentRow({super.key, required this.stat});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playable = findTrackInLibrary(ref, stat.id);
    final when = formatRelativeTime(stat.lastPlayed);

    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: playable == null
            ? null
            : () => ref.read(audioPlayerProvider.notifier).playTrack(playable),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
          child: Row(
            children: [
              Artwork(url: stat.artUrl, size: 38, radius: 5),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      stat.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: AppFont.body,
                        fontWeight: FontWeight.w500,
                        color: AppConstants.textPrimary,
                      ),
                    ),
                    Text(
                      stat.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: AppFont.small,
                        color: AppConstants.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (when.isNotEmpty)
                Text(
                  when,
                  style: const TextStyle(
                    fontSize: AppFont.small,
                    color: AppConstants.textTertiary,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
