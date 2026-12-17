import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/discovery_controller.dart';
import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:ascent_core/presentation/kazuro_ui.dart';
import 'package:ascent_core/presentation/ui.dart';

import '../shell_state.dart';
import '../widgets/discovery_widgets.dart';
import '../widgets/track_tile.dart';
import 'artist_page.dart';
import 'collection_page.dart';

class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  static String _today() {
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    const days = [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
    ];
    final now = DateTime.now();
    return '${days[now.weekday - 1]}, ${months[now.month - 1]} ${now.day}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryControllerProvider);

    return RefreshIndicator(
      color: AppConstants.textPrimary,
      backgroundColor: AppConstants.surfaceRaised,
      onRefresh: () =>
          ref.read(libraryControllerProvider.notifier).refreshHomeFeeds(),
      child: ListView(
        padding: EdgeInsets.only(
          top: MediaQuery.paddingOf(context).top + 16,
          bottom: bottomInset(context),
        ),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 22),
            child: KazuroWordmark(size: 28),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_today().toUpperCase(), style: AppText.overline),
                const SizedBox(height: 4),
                Text(
                  greetingFor(DateTime.now()),
                  style: AppText.heroTitle.copyWith(fontSize: 38),
                ),
              ],
            ),
          ),
          const _QuickPicks(),
          if (library.recentlyPlayed.isNotEmpty)
            _Shelf(
              title: 'Recently played',
              tracks: library.withoutHidden(library.recentlyPlayed),
              isLoading: false,
            ),
          const NewReleasesShelf(),
          const _FollowedArtists(),
          _Shelf(
            title: 'Top charts',
            tracks: library.withoutHidden(library.deezerCharts),
            isLoading: library.isLoadingTrending,
          ),
          _Shelf(
            title: 'Trending on Audius',
            tracks: library.withoutHidden(library.trendingAudius),
            isLoading: library.isLoadingTrending,
          ),
        ],
      ),
    );
  }
}

/// Shortcuts to Liked songs and the first playlists, two to a row.
class _QuickPicks extends ConsumerWidget {
  const _QuickPicks();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final liked = ref.watch(
      libraryControllerProvider.select((s) => s.likedTracks.isNotEmpty),
    );
    final playlists = ref.watch(
      libraryControllerProvider.select((s) => s.sortedPlaylists),
    );
    void open(CollectionKind kind, {String? playlistId}) =>
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => CollectionPage(kind: kind, playlistId: playlistId),
          ),
        );

    final tiles = [
      if (liked)
        _QuickPick(
          cover: const IconCover(
            icon: LucideIcons.heart,
            color: AppConstants.liked,
            size: 52,
            radius: 0,
          ),
          title: 'Liked songs',
          onTap: () => open(CollectionKind.liked),
        ),
      for (final playlist in playlists.take(liked ? 5 : 6))
        _QuickPick(
          cover: playlist.displayCoverUrl == null
              ? const IconCover(
                  icon: LucideIcons.listMusic,
                  color: AppConstants.slate,
                  size: 52,
                  radius: 0,
                )
              : Artwork(url: playlist.displayCoverUrl, size: 52, radius: 0),
          title: playlist.name,
          onTap: () => open(CollectionKind.playlist, playlistId: playlist.id),
        ),
    ];
    if (tiles.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 26),
      child: LayoutBuilder(
        builder: (context, box) {
          const gap = 8.0;
          final width = (box.maxWidth - gap) / 2;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final tile in tiles) SizedBox(width: width, child: tile),
            ],
          );
        },
      ),
    );
  }
}

class _QuickPick extends StatelessWidget {
  final Widget cover;
  final String title;
  final VoidCallback onTap;

  const _QuickPick({
    required this.cover,
    required this.title,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withOpacity(0.07),
      borderRadius: BorderRadius.circular(6),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 52,
          child: Row(
            children: [
              cover,
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: AppFont.caption,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                    color: AppConstants.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
            ],
          ),
        ),
      ),
    );
  }
}

/// Round photos of the artists the user follows.
class _FollowedArtists extends ConsumerWidget {
  const _FollowedArtists();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final artists = ref.watch(followProvider);
    if (artists.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Text('Artists you follow', style: AppText.sectionTitle),
          ),
          SizedBox(
            height: 132,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: artists.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (_, i) {
                final artist = artists[i];
                return GestureDetector(
                  onTap: () => openArtist(ref, (
                    deezerId: artist.deezerId,
                    name: artist.name,
                  )),
                  child: SizedBox(
                    width: 96,
                    child: Column(
                      children: [
                        ClipOval(
                          child: SizedBox.square(
                            dimension: 96,
                            child: artist.pictureUrl == null
                                ? Container(
                                    color: AppConstants.surfaceRaised,
                                    child: const Icon(
                                      LucideIcons.user,
                                      color: AppConstants.textTertiary,
                                    ),
                                  )
                                : CachedNetworkImage(
                                    imageUrl: artist.pictureUrl!,
                                    fit: BoxFit.cover,
                                    errorWidget: (_, _, _) => Container(
                                      color: AppConstants.surfaceRaised,
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          artist.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: AppFont.caption,
                            fontWeight: FontWeight.w600,
                            color: AppConstants.textPrimary,
                          ),
                        ),
                      ],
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
}

class _Shelf extends StatelessWidget {
  final String title;
  final List<MusicTrack> tracks;
  final bool isLoading;

  const _Shelf({
    required this.title,
    required this.tracks,
    required this.isLoading,
  });

  @override
  Widget build(BuildContext context) {
    if (tracks.isEmpty && !isLoading) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: Text(title, style: AppText.sectionTitle),
          ),
          SizedBox(
            height: 196,
            child: tracks.isEmpty
                ? const SkeletonShelf(cardSize: 128)
                : ListView.builder(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    itemCount: tracks.length,
                    itemBuilder: (_, i) =>
                        TrackCard(track: tracks[i], queue: tracks),
                  ),
          ),
        ],
      ),
    );
  }
}
