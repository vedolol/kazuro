import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/listening_stats.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/presentation/stats_widgets.dart';
import 'package:ascent_core/presentation/ui.dart';

class ListeningStatsView extends ConsumerStatefulWidget {
  const ListeningStatsView({super.key});

  @override
  ConsumerState<ListeningStatsView> createState() => _ListeningStatsViewState();
}

class _ListeningStatsViewState extends ConsumerState<ListeningStatsView> {
  StatsSortMode _sortMode = StatsSortMode.plays;
  bool _showAllSongs = false;
  bool _showAllArtists = false;

  @override
  Widget build(BuildContext context) {
    final allStats = ref.watch(listeningStatsProvider);
    final stats = ref.watch(scopedListeningStatsProvider);
    final devices = ref.watch(statsDevicesProvider);
    final scope = ref.watch(statsScopeProvider);

    if (allStats.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 70),
        child: EmptyState(
          icon: LucideIcons.chartNoAxesColumn,
          title: 'No listening stats yet',
          message:
              'Play a few songs and your most played tracks will appear here.',
        ),
      );
    }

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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                devices.length > 1 && scope == StatsScope.all
                    ? 'Combined across ${devices.length} devices · updates live as you listen.'
                    : 'Updates live while you listen.',
                style: const TextStyle(
                  fontSize: AppFont.caption,
                  color: AppConstants.textTertiary,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: () async {
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (dialogContext) => AlertDialog(
                    title: const Text('Reset listening stats?'),
                    content: const Text(
                      'Play counts and listening time on this device will be cleared.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(dialogContext).pop(false),
                        child: const Text('Cancel'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.of(dialogContext).pop(true),
                        child: const Text('Reset'),
                      ),
                    ],
                  ),
                );
                if (confirmed == true) {
                  await ref.read(listeningStatsProvider.notifier).reset();
                }
              },
              icon: const Icon(LucideIcons.rotateCcw, size: 15),
              label: const Text('Reset'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        const StatsDeviceFilterBar(),
        const SizedBox(height: 14),
        if (stats.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 50),
            child: EmptyState(
              icon: LucideIcons.smartphone,
              title: 'No stats for this device yet',
              message: 'Play a few songs on it or switch back to All devices.',
            ),
          )
        else ...[
          if (popular != null)
            StatsHeroCard(
              popular: popular,
              totalSeconds: stats.totalSeconds,
            ),
          const SizedBox(height: 12),
          StatsMetricGrid(stats: stats),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final activity = StatsActivityChart(stats: stats);
              final clock = StatsTimeOfDayCard(stats: stats);
              if (stats.timeOfDay.isEmpty || constraints.maxWidth < 560) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    activity,
                    if (!stats.timeOfDay.isEmpty) ...[
                      const SizedBox(height: 12),
                      clock,
                    ],
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: activity),
                  const SizedBox(width: 12),
                  Expanded(flex: 2, child: clock),
                ],
              );
            },
          ),
          if (devices.length > 1 && scope == StatsScope.all) ...[
            const SizedBox(height: 12),
            const StatsDeviceBreakdownCard(),
          ],
          const SizedBox(height: 22),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Charts',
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
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final songsCol = _SongsSection(
                songs: songs,
                totalCount: allTracks.length,
                maxMetric: maxTrackMetric,
                sortMode: _sortMode,
                expanded: _showAllSongs,
                onToggleExpand: () =>
                    setState(() => _showAllSongs = !_showAllSongs),
              );
              final artistsCol = _ArtistsSection(
                artists: artists,
                totalCount: allArtists.length,
                maxMetric: maxArtistMetric,
                sortMode: _sortMode,
                expanded: _showAllArtists,
                onToggleExpand: () =>
                    setState(() => _showAllArtists = !_showAllArtists),
              );
              if (constraints.maxWidth < 560) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    songsCol,
                    const SizedBox(height: 20),
                    artistsCol,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: songsCol),
                  const SizedBox(width: 24),
                  Expanded(flex: 2, child: artistsCol),
                ],
              );
            },
          ),
          if (recent.isNotEmpty) ...[
            const SizedBox(height: 22),
            const Text(
              'Recently played',
              style: TextStyle(
                fontSize: AppFont.title,
                fontWeight: FontWeight.w700,
                color: AppConstants.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            for (final t in recent) StatsRecentRow(stat: t),
          ],
        ],
      ],
    );
  }
}

class _SongsSection extends StatelessWidget {
  final List<TrackListeningStat> songs;
  final int totalCount;
  final int maxMetric;
  final StatsSortMode sortMode;
  final bool expanded;
  final VoidCallback onToggleExpand;

  const _SongsSection({
    required this.songs,
    required this.totalCount,
    required this.maxMetric,
    required this.sortMode,
    required this.expanded,
    required this.onToggleExpand,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Top songs',
                style: TextStyle(
                  fontSize: AppFont.title,
                  fontWeight: FontWeight.w700,
                  color: AppConstants.textPrimary,
                ),
              ),
            ),
            if (totalCount > 6)
              TextButton(
                onPressed: onToggleExpand,
                child: Text(expanded ? 'Show less' : 'Show more'),
              ),
          ],
        ),
        const SizedBox(height: 4),
        for (var i = 0; i < songs.length; i++)
          StatsSongRow(
            index: i + 1,
            stat: songs[i],
            ratio: maxMetric <= 0
                ? 0
                : (sortMode == StatsSortMode.time
                          ? songs[i].seconds
                          : songs[i].plays) /
                      maxMetric,
            sortMode: sortMode,
          ),
      ],
    );
  }
}

class _ArtistsSection extends StatelessWidget {
  final List<ArtistListeningStat> artists;
  final int totalCount;
  final int maxMetric;
  final StatsSortMode sortMode;
  final bool expanded;
  final VoidCallback onToggleExpand;

  const _ArtistsSection({
    required this.artists,
    required this.totalCount,
    required this.maxMetric,
    required this.sortMode,
    required this.expanded,
    required this.onToggleExpand,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Top artists',
                style: TextStyle(
                  fontSize: AppFont.title,
                  fontWeight: FontWeight.w700,
                  color: AppConstants.textPrimary,
                ),
              ),
            ),
            if (totalCount > 6)
              TextButton(
                onPressed: onToggleExpand,
                child: Text(expanded ? 'Show less' : 'Show more'),
              ),
          ],
        ),
        const SizedBox(height: 4),
        for (var i = 0; i < artists.length; i++)
          StatsArtistRow(
            index: i + 1,
            stat: artists[i],
            ratio: maxMetric <= 0
                ? 0
                : (sortMode == StatsSortMode.time
                          ? artists[i].seconds
                          : artists[i].plays) /
                      maxMetric,
            sortMode: sortMode,
          ),
      ],
    );
  }
}
