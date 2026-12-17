import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/listening_stats.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/presentation/stats_widgets.dart';
import 'package:ascent_core/presentation/ui.dart';

import '../shell_state.dart';

class StatsPage extends ConsumerStatefulWidget {
  const StatsPage({super.key});

  @override
  ConsumerState<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends ConsumerState<StatsPage> {
  StatsSortMode _sortMode = StatsSortMode.plays;
  bool _showAllSongs = false;
  bool _showAllArtists = false;

  @override
  Widget build(BuildContext context) {
    final allStats = ref.watch(listeningStatsProvider);
    final stats = ref.watch(scopedListeningStatsProvider);
    final devices = ref.watch(statsDevicesProvider);
    final scope = ref.watch(statsScopeProvider);

    final popular = stats.mostPopular;
    final allTracks = _sortMode == StatsSortMode.time
        ? stats.topTracksByTime
        : stats.topTracks;
    final allArtists = _sortMode == StatsSortMode.time
        ? stats.topArtistsByTime
        : stats.topArtists;
    final songs = allTracks.take(_showAllSongs ? 20 : 6).toList();
    final artists = allArtists.take(_showAllArtists ? 20 : 6).toList();
    final recent = stats.recentTracks.take(6).toList();

    final maxTrackMetric = songs.isEmpty
        ? 1
        : (_sortMode == StatsSortMode.time
              ? songs.first.seconds
              : songs.first.plays);
    final maxArtistMetric = artists.isEmpty
        ? 1
        : (_sortMode == StatsSortMode.time
              ? artists.first.seconds
              : artists.first.plays);

    return Scaffold(
      appBar: AppBar(
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Listening stats',
          style: TextStyle(
            fontSize: AppFont.heading,
            fontWeight: FontWeight.w700,
          ),
        ),
        actions: [
          if (!allStats.isEmpty)
            IconButton(
              icon: const Icon(LucideIcons.trash2, size: 20),
              tooltip: 'Reset stats',
              onPressed: () async {
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: const Text('Reset listening stats?'),
                    content: const Text(
                      'Play counts and listening time on this device will be cleared.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(c).pop(false),
                        child: const Text('Cancel'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.of(c).pop(true),
                        child: const Text('Reset'),
                      ),
                    ],
                  ),
                );
                if (confirmed == true) {
                  await ref.read(listeningStatsProvider.notifier).reset();
                }
              },
            ),
        ],
      ),
      body: allStats.isEmpty
          ? const EmptyState(
              icon: LucideIcons.chartNoAxesColumn,
              title: 'No listening stats yet',
              message: 'Play a few songs and your stats will appear here.',
            )
          : ListView(
              padding: EdgeInsets.fromLTRB(20, 8, 20, bottomInset(context)),
              children: [
                const StatsDeviceFilterBar(),
                const SizedBox(height: 14),
                if (stats.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 64),
                    child: EmptyState(
                      icon: LucideIcons.monitor,
                      title: 'No stats for this device yet',
                      message:
                          'Play a few songs on it or switch back to All devices.',
                    ),
                  )
                else ...[
                  if (popular != null)
                    StatsHeroCard(
                      popular: popular,
                      totalSeconds: stats.totalSeconds,
                      compact: true,
                    ),
                  const SizedBox(height: 12),
                  StatsMetricGrid(stats: stats, twoColumns: true),
                  const SizedBox(height: 12),
                  StatsActivityChart(stats: stats),
                  if (!stats.timeOfDay.isEmpty) ...[
                    const SizedBox(height: 12),
                    StatsTimeOfDayCard(stats: stats),
                  ],
                  if (devices.length > 1 && scope == StatsScope.all) ...[
                    const SizedBox(height: 12),
                    const StatsDeviceBreakdownCard(),
                  ],
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Top songs',
                          style: TextStyle(
                            fontSize: AppFont.heading,
                            fontWeight: FontWeight.w700,
                            color: AppConstants.textPrimary,
                          ),
                        ),
                      ),
                      StatsSortToggle(
                        mode: _sortMode,
                        onChanged: (mode) => setState(() => _sortMode = mode),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  for (var i = 0; i < songs.length; i++)
                    StatsSongRow(
                      index: i + 1,
                      stat: songs[i],
                      ratio: maxTrackMetric <= 0
                          ? 0
                          : (sortModeValue(songs[i], _sortMode)) /
                                maxTrackMetric,
                      sortMode: _sortMode,
                    ),
                  if (allTracks.length > 6)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: () =>
                            setState(() => _showAllSongs = !_showAllSongs),
                        child: Text(_showAllSongs ? 'Show less' : 'Show more'),
                      ),
                    ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Top artists',
                          style: TextStyle(
                            fontSize: AppFont.heading,
                            fontWeight: FontWeight.w700,
                            color: AppConstants.textPrimary,
                          ),
                        ),
                      ),
                      if (allArtists.length > 6)
                        TextButton(
                          onPressed: () => setState(
                            () => _showAllArtists = !_showAllArtists,
                          ),
                          child: Text(
                            _showAllArtists ? 'Show less' : 'Show more',
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  for (var i = 0; i < artists.length; i++)
                    StatsArtistRow(
                      index: i + 1,
                      stat: artists[i],
                      ratio: maxArtistMetric <= 0
                          ? 0
                          : (_sortMode == StatsSortMode.time
                                    ? artists[i].seconds
                                    : artists[i].plays) /
                                maxArtistMetric,
                      sortMode: _sortMode,
                    ),
                  if (recent.isNotEmpty) ...[
                    const SizedBox(height: 22),
                    const Text(
                      'Recently played',
                      style: TextStyle(
                        fontSize: AppFont.heading,
                        fontWeight: FontWeight.w700,
                        color: AppConstants.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final t in recent) StatsRecentRow(stat: t),
                  ],
                  const SizedBox(height: 22),
                  Text(
                    devices.length > 1 && scope == StatsScope.all
                        ? 'Combined across ${devices.length} devices · updates live as you listen.'
                        : 'Stats update while you listen.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: AppFont.small,
                      color: AppConstants.textTertiary,
                    ),
                  ),
                ],
              ],
            ),
    );
  }

  static int sortModeValue(TrackListeningStat stat, StatsSortMode mode) =>
      mode == StatsSortMode.time ? stat.seconds : stat.plays;
}
