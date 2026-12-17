import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/artist_controller.dart';
import 'package:ascent_core/application/discovery_controller.dart';

import '../../../core/theme/horizontal_shelf.dart';

import 'package:ascent_core/core/utils/playlist_cover.dart';
import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_core/application/lyrics_search_controller.dart';
import 'package:ascent_core/application/recommendations.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/core/theme/dynamic_theme_provider.dart';
import 'package:ascent_core/presentation/kazuro_ui.dart';
import 'package:ascent_core/presentation/ui.dart';
import 'package:ascent_core/presentation/taste_lab.dart';
import 'package:ascent_core/core/utils/share_links.dart';
import 'package:ascent_core/domain/models/artist_profile.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:ascent_core/domain/models/playlist.dart';
import 'package:ascent_core/presentation/artists_text.dart';

import 'album_view.dart';
import 'artist_profile_view.dart';
import 'collection_header.dart';
import 'downloads_view.dart';
import 'library_view.dart';
import 'lyrics_page.dart';
import 'following_view.dart';
import 'playlist_actions.dart';
import 'playlist_edit_dialog.dart';
import 'track_context_menu.dart';

class CenterStageView extends ConsumerWidget {
  const CenterStageView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(
      libraryControllerProvider.select((s) => s.activeView),
    );
    final playlistId = ref.watch(
      libraryControllerProvider.select((s) => s.selectedPlaylistId),
    );
    final artist = view == ActiveView.artist
        ? ref.watch(openArtistProvider)
        : null;
    final album = view == ActiveView.album
        ? ref.watch(openAlbumProvider)
        : null;

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      child: KeyedSubtree(
        key: ValueKey(
          '$view$playlistId${artist?.deezerId}${artist?.name}$album',
        ),
        child: switch (view) {
          ActiveView.home => const _HomeView(),
          ActiveView.search => const _SearchView(),
          ActiveView.tasteLab => const _TasteLabView(),
          ActiveView.liked => const _LikedView(),
          ActiveView.localFolders => const _LocalFilesView(),
          ActiveView.playlistDetail => const _PlaylistView(),
          ActiveView.hidden => const _HiddenView(),
          ActiveView.artist => const ArtistProfileView(),
          ActiveView.album => const AlbumView(),
          ActiveView.following => const FollowingView(),
          ActiveView.downloads => const DownloadsView(),
          ActiveView.library => const LibraryView(),
          ActiveView.lyrics => const LyricsPage(),
        },
      ),
    );
  }
}

class _TasteLabView extends ConsumerWidget {
  const _TasteLabView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentId = ref.watch(
      audioPlayerProvider.select((player) => player.currentTrack?.id),
    );
    final playing = ref.watch(
      audioPlayerProvider.select((player) => player.isPlaying),
    );
    final library = ref.watch(libraryControllerProvider);
    final accent =
        ref.watch(dynamicThemeProvider.select((theme) => theme.accentColor)) ??
        AppConstants.defaultAccent;
    return TasteLabSurface(
      trackBuilder: (context, track, queue, index) => _TrackRow(
        number: index + 1,
        track: track,
        queue: queue,
        isCurrent: currentId == track.id,
        isPlaying: currentId == track.id && playing,
        isLiked: library.isTrackLiked(track),
        accent: accent,
        showAlbum: true,
        source: 'taste-lab',
      ),
    );
  }
}

/// Hover state for song rows/cards. Resting on a song for a moment starts
/// looking up its stream so a click plays almost immediately.
mixin _HoverPrefetch<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  bool _hovered = false;
  Timer? _prefetchTimer;

  void _onHover(bool hovered, MusicTrack track) {
    setState(() => _hovered = hovered);
    _prefetchTimer?.cancel();
    if (hovered) {
      _prefetchTimer = Timer(const Duration(milliseconds: 350), () {
        ref.read(audioPlayerProvider.notifier).prefetch(track);
      });
    }
  }

  @override
  void dispose() {
    _prefetchTimer?.cancel();
    super.dispose();
  }
}

void _play(
  WidgetRef ref,
  MusicTrack track,
  List<MusicTrack> queue, {
  String? source,
}) {
  ref
      .read(audioPlayerProvider.notifier)
      .playTrack(track, newQueue: queue, source: source);
}

// ==========================================
// HOME
// ==========================================
class _HomeView extends ConsumerWidget {
  const _HomeView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryControllerProvider);
    final now = DateTime.now();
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

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(32, 28, 32, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${days[now.weekday - 1]}, ${months[now.month - 1]} ${now.day}'
                    .toUpperCase(),
                style: AppText.overline,
              ),
              const SizedBox(height: 6),
              Text(greetingFor(now), style: AppText.heroTitle),
            ],
          ),
        ),
        const _NowPlayingHero(),
        const _QuickPicks(),
        if (library.recentlyPlayed.isNotEmpty)
          _Shelf(
            title: 'Recently played',
            tracks: library.withoutHidden(library.recentlyPlayed),
            isLoading: false,
          ),
        const _NewReleasesShelf(),
        const _FollowedArtists(),
        _Shelf(
          title: 'Top charts',
          tracks: library.withoutHidden(library.deezerCharts),
          isLoading: library.isLoadingTrending,
        ),
      ],
    );
  }
}

/// The Explore tab before anything is typed: Taste Lab, moods and genres to
/// search, and what is popular right now.
class _ExploreHome extends ConsumerWidget {
  final Widget modeSwitch;

  const _ExploreHome({required this.modeSwitch});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryControllerProvider);
    final controller = ref.read(libraryControllerProvider.notifier);
    return LayoutBuilder(
      builder: (context, box) {
        const pad = 32.0;
        const gap = 14.0;
        final width = box.maxWidth - pad * 2;
        final columns = (width / 190).floor().clamp(2, 6);
        final cell = (width - gap * (columns - 1)) / columns;
        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            const PageHeader(
              title: 'Explore',
              subtitle: 'Find something new. Search anything with Ctrl + K.',
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(pad, 0, pad, 24),
              child: Align(alignment: Alignment.centerLeft, child: modeSwitch),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(pad, 0, pad, 32),
              child: Pressable(
                label: 'Taste Lab',
                radius: BorderRadius.circular(AppConstants.radiusPanel),
                onPressed: () => controller.navigateTo(ActiveView.tasteLab),
                builder: (context, hovered) => AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  height: 150,
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(
                      AppConstants.radiusPanel,
                    ),
                    border: Border.all(
                      color: hovered
                          ? AppConstants.glassHighlight
                          : AppConstants.glassBorder,
                    ),
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0xFF1E3A8A),
                        Color(0xFF6D28D9),
                        Color(0xFFBE185D),
                      ],
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 72,
                        height: 72,
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.14),
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: AppConstants.glassHighlight,
                          ),
                        ),
                        child: const Icon(
                          LucideIcons.flaskConical,
                          size: 32,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 22),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Taste Lab',
                              style: TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -1,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Mixes built from what you actually play, '
                              'with a few surprises.',
                              style: TextStyle(
                                fontSize: AppFont.body,
                                color: Colors.white.withOpacity(0.8),
                              ),
                            ),
                          ],
                        ),
                      ),
                      AnimatedSlide(
                        offset: Offset(hovered ? 0.15 : 0, 0),
                        duration: const Duration(milliseconds: 200),
                        child: const Icon(
                          LucideIcons.arrowRight,
                          color: Colors.white,
                          size: 24,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(pad, 0, pad, 14),
              child: Text('Moods & genres', style: AppText.sectionTitle),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(pad, 0, pad, 32),
              child: Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final g in exploreGenres)
                    SizedBox(
                      width: cell,
                      child: GenreTile(
                        genre: g,
                        onTap: () => controller.performSearch(g.$1),
                      ),
                    ),
                ],
              ),
            ),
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
        );
      },
    );
  }
}

/// The playing song as a big glass card at the top of Home, tinted with its
/// cover colours. Hidden when nothing plays.
class _NowPlayingHero extends ConsumerWidget {
  const _NowPlayingHero();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final track = ref.watch(audioPlayerProvider.select((p) => p.currentTrack));
    final isPlaying = ref.watch(audioPlayerProvider.select((p) => p.isPlaying));
    final theme = ref.watch(dynamicThemeProvider);
    if (track == null) return const SizedBox.shrink();
    final nav = ref.read(libraryControllerProvider.notifier);
    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 0, 32, 28),
      child: Container(
        height: 200,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppConstants.radiusPanel + 4),
          border: Border.all(color: AppConstants.glassBorder),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              toneDown(theme.dominantColor).withOpacity(0.85),
              toneDown(theme.vibrantColor).withOpacity(0.45),
              AppConstants.glass,
            ],
            stops: const [0, 0.5, 1],
          ),
        ),
        child: Row(
          children: [
            Padding(
              padding: const EdgeInsets.all(22),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x80000000),
                      blurRadius: 30,
                      offset: Offset(0, 12),
                    ),
                  ],
                ),
                child: Artwork(url: track.artUrl, size: 156, radius: 18),
              ),
            ),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (isPlaying) ...[
                        const PlayingBars(
                          playing: true,
                          color: Colors.white,
                          size: 12,
                        ),
                        const SizedBox(width: 8),
                      ],
                      Text(
                        isPlaying ? 'NOW PLAYING' : 'PAUSED',
                        style: AppText.overline.copyWith(
                          color: Colors.white.withOpacity(0.8),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 34,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -1.2,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 4),
                  ArtistsText(
                    track,
                    style: TextStyle(
                      fontSize: AppFont.title,
                      color: Colors.white.withOpacity(0.75),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      PlayButton(
                        isPlaying: isPlaying,
                        size: 44,
                        color: Colors.white,
                        onPressed: () => ref
                            .read(audioPlayerProvider.notifier)
                            .togglePlayPause(),
                      ),
                      const SizedBox(width: 12),
                      PillButton(
                        label: 'Lyrics',
                        icon: LucideIcons.micVocal,
                        onPressed: () => nav.navigateTo(ActiveView.lyrics),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 28),
          ],
        ),
      ),
    );
  }
}

/// Shortcuts to Liked songs and the first playlists, with a Play button on
/// hover.
class _QuickPicks extends ConsumerWidget {
  const _QuickPicks();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final liked = ref.watch(
      libraryControllerProvider.select((s) => s.likedTracks),
    );
    final playlists = ref.watch(
      libraryControllerProvider.select((s) => s.sortedPlaylists),
    );
    final nav = ref.read(libraryControllerProvider.notifier);
    final tiles = [
      if (liked.isNotEmpty)
        _QuickPick(
          cover: const IconCover(
            icon: LucideIcons.heart,
            color: AppConstants.liked,
            size: 64,
            radius: 0,
          ),
          color: AppConstants.liked,
          title: 'Liked songs',
          tracks: liked,
          source: 'liked',
          onOpen: () => nav.navigateTo(ActiveView.liked),
        ),
      for (final playlist in playlists.take(liked.isNotEmpty ? 5 : 6))
        _QuickPick(
          cover: playlist.displayCoverUrl == null
              ? const IconCover(
                  icon: LucideIcons.listMusic,
                  color: AppConstants.slate,
                  size: 64,
                  radius: 0,
                )
              : Artwork(url: playlist.displayCoverUrl, size: 64, radius: 0),
          coverUrl: playlist.displayCoverUrl,
          title: playlist.name,
          tracks: playlist.tracks,
          source: 'playlist:${playlist.id}',
          onOpen: () => nav.navigateTo(
            ActiveView.playlistDetail,
            playlistId: playlist.id,
          ),
        ),
    ];
    if (tiles.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(32, 0, 32, 30),
      child: LayoutBuilder(
        builder: (context, box) {
          const gap = 10.0;
          final columns = box.maxWidth > 700 ? 3 : 2;
          final width = (box.maxWidth - gap * (columns - 1)) / columns;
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

class _QuickPick extends ConsumerWidget {
  final Widget cover;
  final String? coverUrl;
  final Color? color;
  final String title;
  final List<MusicTrack> tracks;
  final String source;
  final VoidCallback onOpen;

  const _QuickPick({
    required this.cover,
    required this.title,
    required this.tracks,
    required this.source,
    required this.onOpen,
    this.coverUrl,
    this.color,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (tone: _, :accent) = watchCoverColors(ref, coverUrl, fallback: color);
    final playingThis = ref.watch(
      audioPlayerProvider.select((p) => p.source == source && p.isPlaying),
    );
    return Pressable(
      onPressed: onOpen,
      label: title,
      radius: BorderRadius.circular(AppConstants.radiusCard),
      builder: (context, hovered) => AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        height: 64,
        clipBehavior: Clip.antiAlias,
        decoration: glassDecoration(
          radius: AppConstants.radiusCard,
          color: hovered ? AppConstants.glassStrong : AppConstants.glass,
          highlighted: hovered,
        ),
        child: Row(
          children: [
            cover,
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: AppFont.body,
                  fontWeight: FontWeight.w700,
                  color: AppConstants.textPrimary,
                ),
              ),
            ),
            AnimatedOpacity(
              opacity: hovered || playingThis ? 1 : 0,
              duration: const Duration(milliseconds: 120),
              child: tracks.isEmpty
                  ? const SizedBox.shrink()
                  : CollectionPlayButton(
                      tracks: tracks,
                      source: source,
                      accent: accent,
                      size: 36,
                    ),
            ),
            const SizedBox(width: 10),
          ],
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
      padding: const EdgeInsets.only(bottom: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(32, 0, 32, 12),
            child: Text('Artists you follow', style: AppText.sectionTitle),
          ),
          SizedBox(
            height: 196,
            child: HorizontalShelf(
              padding: const EdgeInsets.symmetric(horizontal: 22),
              itemCount: artists.length,
              spacing: 4,
              itemBuilder: (_, i) {
                final artist = artists[i];
                return Pressable(
                  onPressed: () => openArtist(ref, (
                    deezerId: artist.deezerId,
                    name: artist.name,
                  )),
                  label: artist.name,
                  builder: (context, hovered) => AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    width: 164,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: hovered ? AppConstants.hover : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      children: [
                        ClipOval(
                          child: SizedBox.square(
                            dimension: 140,
                            child: artist.pictureUrl == null
                                ? Container(
                                    color: AppConstants.surfaceRaised,
                                    child: const Icon(
                                      LucideIcons.user,
                                      size: 40,
                                      color: AppConstants.textTertiary,
                                    ),
                                  )
                                : Artwork(
                                    url: artist.pictureUrl,
                                    size: 140,
                                    radius: 0,
                                  ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          artist.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: AppFont.body,
                            fontWeight: FontWeight.w600,
                            color: AppConstants.textPrimary,
                          ),
                        ),
                        const Text(
                          'Artist',
                          style: TextStyle(
                            fontSize: AppFont.caption,
                            color: AppConstants.textSecondary,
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
    final scale = context.uiScale;

    return Padding(
      padding: EdgeInsets.only(bottom: 28 * scale),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(32 * scale, 0, 32 * scale, 12 * scale),
            child: Text(title, style: AppText.sectionTitle),
          ),
          SizedBox(
            height: 240 * scale,
            child: tracks.isEmpty
                ? SkeletonShelf(
                    cardSize: 152 * scale,
                    spacing: 20 * scale,
                    padding: EdgeInsets.symmetric(horizontal: 32 * scale),
                  )
                : HorizontalShelf(
                    padding: EdgeInsets.symmetric(horizontal: 32 * scale),
                    itemCount: tracks.length,
                    spacing: 14 * scale,
                    itemBuilder: (_, i) =>
                        _TrackCard(track: tracks[i], queue: tracks),
                  ),
          ),
        ],
      ),
    );
  }
}

class _TrackCard extends ConsumerStatefulWidget {
  final MusicTrack track;
  final List<MusicTrack> queue;

  const _TrackCard({required this.track, required this.queue});

  @override
  ConsumerState<_TrackCard> createState() => _TrackCardState();
}

class _TrackCardState extends ConsumerState<_TrackCard> with _HoverPrefetch {
  @override
  Widget build(BuildContext context) {
    final isCurrent = ref.watch(
      audioPlayerProvider.select((p) => p.currentTrack?.id == widget.track.id),
    );
    final isPlaying = ref.watch(audioPlayerProvider.select((p) => p.isPlaying));
    final accent = ref.watch(dynamicThemeProvider.select((t) => t.accentColor));
    final scale = context.uiScale;

    return Pressable(
      onHover: (hovered) => _onHover(hovered, widget.track),
      onPressed: () {
        if (isCurrent) {
          ref.read(audioPlayerProvider.notifier).togglePlayPause();
        } else {
          _play(ref, widget.track, widget.queue);
        }
      },
      onSecondaryTap: (position) => showTrackMenu(
        context: context,
        ref: ref,
        track: widget.track,
        position: position,
      ),
      label: widget.track.title,
      builder: (context, _) => AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        width: 176 * scale,
        padding: EdgeInsets.all(12 * scale),
        decoration: glassDecoration(
          radius: AppConstants.radiusCard + 4,
          color: _hovered ? AppConstants.glassStrong : AppConstants.glass,
          highlighted: _hovered,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                Artwork(
                  url: widget.track.artUrl,
                  size: 152 * scale,
                  radius: 12,
                ),
                Positioned(
                  right: 8,
                  bottom: 8,
                  child: AnimatedOpacity(
                    opacity: _hovered || isCurrent ? 1 : 0,
                    duration: const Duration(milliseconds: 120),
                    child: IgnorePointer(
                      child: PlayButton(
                        isPlaying: isCurrent && isPlaying,
                        size: 38,
                        color: accent,
                        onPressed: () {},
                      ),
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 10 * scale),
            Text(
              widget.track.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: AppFont.body,
                fontWeight: FontWeight.w600,
                color: isCurrent ? accent : AppConstants.textPrimary,
              ),
            ),
            SizedBox(height: 3 * scale),
            ArtistsText(
              widget.track,
              style: const TextStyle(
                fontSize: AppFont.caption,
                color: AppConstants.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ==========================================
// SEARCH
// ==========================================
class _SearchView extends ConsumerStatefulWidget {
  const _SearchView();

  @override
  ConsumerState<_SearchView> createState() => _SearchViewState();
}

class _SearchViewState extends ConsumerState<_SearchView> {
  String? _lastLyricsQuery;
  List<MusicTrack> _libraryTracks = const [];

  List<MusicTrack> _libraryForLyrics(LibraryState library) {
    final unique = <String, MusicTrack>{};
    void add(Iterable<MusicTrack> tracks) {
      for (final track in tracks) {
        if (library.isTrackHidden(track)) continue;
        unique.putIfAbsent(track.id, () => track);
      }
    }

    add(library.likedTracks);
    for (final playlist in library.playlists) {
      add(playlist.tracks);
    }
    add(library.recentlyPlayed);
    add(library.localTracks);
    add(library.trendingAudius);
    add(library.deezerCharts);
    add(library.searchResults);
    return unique.values.toList();
  }

  void _searchLyrics(String query, List<MusicTrack> tracks) {
    _lastLyricsQuery = query;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(lyricsSearchProvider.notifier).search(query, library: tracks);
    });
  }

  Widget _modeSwitch(bool lyricsMode, LibraryState library) {
    return PillTabs<bool>(
      compact: true,
      tabs: const [
        PillTab(false, 'Songs & artists', icon: LucideIcons.music),
        PillTab(true, 'Lyrics', icon: LucideIcons.quote),
      ],
      selected: lyricsMode,
      onSelect: (lyrics) {
        ref.read(lyricsSearchModeProvider.notifier).state = lyrics;
        if (lyrics) _searchLyrics(library.searchQuery, _libraryTracks);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(libraryControllerProvider);
    final lyricsMode = ref.watch(lyricsSearchModeProvider);
    final lyrics = ref.watch(lyricsSearchProvider);
    _libraryTracks = _libraryForLyrics(library);
    if (lyricsMode && _lastLyricsQuery != library.searchQuery) {
      _searchLyrics(library.searchQuery, _libraryTracks);
    }

    if (!lyricsMode && library.searchQuery.isEmpty) {
      return _ExploreHome(modeSwitch: _modeSwitch(lyricsMode, library));
    }

    final Widget body;
    if (lyricsMode) {
      body = _lyricsBody(context, library, lyrics);
    } else if (library.isLoadingSearch && library.searchResults.isEmpty) {
      body = const SingleChildScrollView(
        physics: NeverScrollableScrollPhysics(),
        child: SkeletonRows(
          count: 10,
          artSize: 40,
          padding: EdgeInsets.symmetric(horizontal: 32, vertical: 8),
        ),
      );
    } else if (library.searchResults.isEmpty) {
      body = EmptyState(
        icon: LucideIcons.searchX,
        title: 'No results for "${library.searchQuery}"',
        message: 'Check the spelling or try different words.',
      );
    } else {
      body = AnimatedOpacity(
        opacity: library.isLoadingSearch ? 0.5 : 1,
        duration: const Duration(milliseconds: 150),
        child: TrackList(
          tracks: library.searchResults,
          header: ArtistSearchCard(query: library.searchQuery),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: lyricsMode
              ? 'Lyric search'
              : 'Results for “${library.searchQuery}”',
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            32 * context.uiScale,
            0,
            32 * context.uiScale,
            12 * context.uiScale,
          ),
          child: Row(
            children: [
              _modeSwitch(lyricsMode, library),
              const Spacer(),
              if (lyricsMode) ...[
                if (lyrics.indexing)
                  Text(
                    'Learning lyrics · ${lyrics.indexed}/${lyrics.total}',
                    style: const TextStyle(
                      fontSize: AppFont.caption,
                      color: AppConstants.textSecondary,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  )
                else if (lyrics.webSearching && lyrics.matches.isEmpty)
                  const Text(
                    'Searching the web…',
                    style: TextStyle(
                      fontSize: AppFont.caption,
                      color: AppConstants.textSecondary,
                    ),
                  )
                else if (library.searchQuery.trim().isNotEmpty &&
                    lyrics.matches.isNotEmpty)
                  Text(
                    '${lyrics.matches.length} ${lyrics.matches.length == 1 ? 'match' : 'matches'}'
                    '${lyrics.webSearching ? ' · web…' : ''}',
                    style: const TextStyle(
                      fontSize: AppFont.caption,
                      color: AppConstants.textSecondary,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  )
                else if (lyrics.total > 0)
                  Text(
                    '${lyrics.indexed}/${lyrics.total} songs known',
                    style: const TextStyle(
                      fontSize: AppFont.caption,
                      color: AppConstants.textTertiary,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                const SizedBox(width: 8),
                IconAction(
                  icon: LucideIcons.refreshCw,
                  size: 16,
                  tooltip: 'Learn lyrics for the missing songs',
                  onPressed: lyrics.indexing
                      ? null
                      : () =>
                            _searchLyrics(library.searchQuery, _libraryTracks),
                ),
              ],
            ],
          ),
        ),
        if (lyricsMode && lyrics.indexing)
          Padding(
            padding: EdgeInsets.fromLTRB(
              32 * context.uiScale,
              0,
              32 * context.uiScale,
              10 * context.uiScale,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                minHeight: 3,
                color: ref.watch(
                  dynamicThemeProvider.select((t) => t.accentColor),
                ),
                backgroundColor: AppConstants.border,
                value: lyrics.total == 0
                    ? null
                    : (lyrics.indexed / lyrics.total).clamp(0.0, 1.0),
              ),
            ),
          ),
        Expanded(child: body),
      ],
    );
  }

  Widget _lyricsBody(
    BuildContext context,
    LibraryState library,
    LyricsSearchState lyrics,
  ) {
    if (library.searchQuery.trim().isEmpty) {
      return const EmptyState(
        icon: LucideIcons.textSearch,
        title: 'Search by lyrics',
        message: 'Type a line you remember, like "I will always love you". Capitals and apostrophes do not matter. Lyrics are learned in the background as soon as you open this tab.',
      );
    }
    if (library.searchQuery.trim().length < 3) {
      return const EmptyState(
        icon: LucideIcons.textSearch,
        title: 'Keep typing',
        message: 'Type at least 3 letters so the search can tell songs apart.',
      );
    }
    if (!lyrics.loaded) {
      return const Center(
        child: CircularProgressIndicator(color: AppConstants.textSecondary),
      );
    }
    if (lyrics.matches.isEmpty) {
      if (lyrics.webSearching) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppConstants.textSecondary,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Searching the web for “${library.searchQuery}”…',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: AppFont.caption,
                  color: AppConstants.textSecondary,
                ),
              ),
            ],
          ),
        );
      }
      if (lyrics.indexing) {
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: AppConstants.textSecondary,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Learning the lyrics of your library…\n'
                '${lyrics.indexed}/${lyrics.total} songs checked',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: AppFont.caption,
                  height: 1.5,
                  color: AppConstants.textSecondary,
                ),
              ),
            ],
          ),
        );
      }
      return EmptyState(
        icon: LucideIcons.searchX,
        title: 'No lyrics match "${library.searchQuery}"',
        message: 'Try fewer or different words.',
      );
    }

    final queue = [for (final match in lyrics.matches) match.track];
    return ListView.builder(
      padding: EdgeInsets.only(
        left: 22 * context.uiScale,
        right: 22 * context.uiScale,
        bottom: 24 * context.uiScale,
      ),
      itemCount: lyrics.matches.length,
      itemBuilder: (context, index) {
        final match = lyrics.matches[index];
        return _LyricsMatchTile(
          match: match,
          onTap: () => _play(ref, match.track, queue),
        );
      },
    );
  }
}

class _LyricsMatchTile extends StatefulWidget {
  final LyricsMatch match;
  final VoidCallback onTap;

  const _LyricsMatchTile({required this.match, required this.onTap});

  @override
  State<_LyricsMatchTile> createState() => _LyricsMatchTileState();
}

class _LyricsMatchTileState extends State<_LyricsMatchTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final track = widget.match.track;
    final scale = context.uiScale;
    return Pressable(
      onPressed: widget.onTap,
      onHover: (hovered) => setState(() => _hovered = hovered),
      label: '${track.title} by ${track.artist}',
      builder: (context, _) => Container(
        height: 68 * scale,
        margin: EdgeInsets.only(bottom: 4 * scale),
        padding: EdgeInsets.symmetric(horizontal: 12 * scale),
        decoration: BoxDecoration(
          color: _hovered ? AppConstants.hover : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            Artwork(url: track.artUrl, size: 44 * scale, radius: 4),
            SizedBox(width: 12 * scale),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppFont.body,
                      fontWeight: FontWeight.w600,
                      color: AppConstants.textPrimary,
                    ),
                  ),
                  SizedBox(height: 1 * scale),
                  Text(
                    '${track.artist}${widget.match.isWeb ? ' · web' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppFont.small,
                      color: AppConstants.textSecondary,
                    ),
                  ),
                  SizedBox(height: 2 * scale),
                  Text(
                    '“${widget.match.line}”',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppFont.small,
                      fontStyle: FontStyle.italic,
                      color: _hovered
                          ? AppConstants.textSecondary
                          : AppConstants.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              LucideIcons.play,
              size: 16,
              color: AppConstants.textTertiary,
            ),
            SizedBox(width: 8 * scale),
          ],
        ),
      ),
    );
  }
}

// ==========================================
// LIKED SONGS
// ==========================================
class _LikedView extends ConsumerWidget {
  const _LikedView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final liked = ref.watch(
      libraryControllerProvider.select((s) => s.likedTracks),
    );
    final header = CollectionHeader(
      cover: const IconCover(
        icon: LucideIcons.heart,
        color: AppConstants.liked,
        size: collectionCoverSize,
        radius: 8,
      ),
      color: AppConstants.liked,
      kind: 'Collection',
      title: 'Liked songs',
      details: CollectionDetails(
        parts: [songCount(liked.length), formatLength(totalDuration(liked))],
      ),
      actions: liked.isEmpty
          ? null
          : (accent) => _CollectionActions(
              tracks: liked,
              source: 'liked',
              accent: accent,
            ),
    );

    if (liked.isEmpty) {
      return _EmptyCollection(
        header: header,
        empty: const EmptyState(
          icon: LucideIcons.heart,
          title: 'Songs you like will appear here',
          message: 'Tap the heart on any song to save it.',
        ),
      );
    }
    return TrackList(
      tracks: liked,
      source: 'liked',
      header: header,
      headerBleeds: true,
      footer: const _Recommendations(source: 'liked'),
    );
  }
}

/// A collection's header above its empty state.
class _EmptyCollection extends StatelessWidget {
  final Widget header;
  final Widget empty;

  const _EmptyCollection({required this.header, required this.empty});

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(child: header),
        SliverFillRemaining(hasScrollBody: false, child: empty),
      ],
    );
  }
}

// ==========================================
// LOCAL FILES
// ==========================================
class _LocalFilesView extends ConsumerWidget {
  const _LocalFilesView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final local = ref.watch(
      libraryControllerProvider.select((s) => s.localTracks),
    );
    final library = ref.read(libraryControllerProvider.notifier);

    final header = CollectionHeader(
      cover: const IconCover(
        icon: LucideIcons.folder,
        color: AppConstants.info,
        size: collectionCoverSize,
        radius: 8,
      ),
      color: AppConstants.info,
      kind: 'Collection',
      title: 'Local files',
      details: local.isEmpty
          ? null
          : CollectionDetails(
              parts: [
                songCount(local.length),
                formatLength(totalDuration(local)),
              ],
            ),
      actions: (accent) => Row(
        children: [
          if (local.isNotEmpty) ...[
            CollectionPlayButton(tracks: local, source: null, accent: accent),
            const SizedBox(width: 12),
            CollectionShuffleButton(tracks: local, source: null),
            const SizedBox(width: 16),
          ],
          PillButton(
            label: 'Add files',
            icon: LucideIcons.filePlus,
            onPressed: library.pickAndImportLocalFiles,
          ),
          const SizedBox(width: 8),
          PillButton(
            label: 'Add folder',
            icon: LucideIcons.folderPlus,
            onPressed: library.pickAndImportDirectory,
          ),
        ],
      ),
    );

    if (local.isEmpty) {
      return _EmptyCollection(
        header: header,
        empty: const EmptyState(
          icon: LucideIcons.hardDrive,
          title: 'No local files yet',
          message: 'Add MP3, FLAC, WAV, M4A or OGG files. Matching .lrc files are used for lyrics.',
        ),
      );
    }
    return TrackList(tracks: local, header: header, headerBleeds: true);
  }
}

// ==========================================
// PLAYLIST
// ==========================================
class _PlaylistView extends ConsumerWidget {
  const _PlaylistView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlist = ref.watch(
      libraryControllerProvider.select((s) => s.selectedPlaylist),
    );

    if (playlist == null) {
      return const EmptyState(
        icon: LucideIcons.listMusic,
        title: 'Playlist not found',
      );
    }

    final count = playlist.tracks.length;
    final source = 'playlist:${playlist.id}';
    final header = CollectionHeader(
      cover: _PlaylistCover(playlist: playlist),
      coverUrl: playlist.displayCoverUrl,
      kind: playlist.pinned ? 'Pinned playlist' : 'Playlist',
      title: playlist.name,
      description: playlist.description,
      details: CollectionDetails(
        parts: [songCount(count), formatLength(playlist.totalDuration)],
      ),
      actions: count == 0
          ? null
          : (accent) => _CollectionActions(
              tracks: playlist.tracks,
              source: source,
              accent: accent,
              playlist: playlist,
            ),
    );

    if (count == 0) {
      return _EmptyCollection(
        header: header,
        empty: const EmptyState(
          icon: LucideIcons.listMusic,
          title: 'This playlist is empty',
          message: 'Use the ⋯ menu on any song to add it here.',
        ),
      );
    }
    return TrackList(
      tracks: playlist.tracks,
      playlistId: playlist.id,
      source: source,
      header: header,
      headerBleeds: true,
      footer: _Recommendations(source: source),
    );
  }
}

// ==========================================
// HIDDEN SONGS
// ==========================================
class _HiddenView extends ConsumerWidget {
  const _HiddenView();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden = ref.watch(
      libraryControllerProvider.select((s) => s.hiddenTracks),
    );
    final header = CollectionHeader(
      cover: const IconCover(
        icon: LucideIcons.eyeOff,
        color: AppConstants.slate,
        size: collectionCoverSize,
        radius: 8,
      ),
      color: AppConstants.slate,
      kind: 'Collection',
      title: 'Hidden songs',
      description: hidden.isEmpty
          ? null
          : 'Left out of search and home, and skipped when playing',
      details: hidden.isEmpty
          ? null
          : CollectionDetails(parts: [songCount(hidden.length)]),
    );
    if (hidden.isEmpty) {
      return _EmptyCollection(
        header: header,
        empty: const EmptyState(
          icon: LucideIcons.eyeOff,
          title: 'No hidden songs',
          message: 'Right-click a song and choose "Hide this song".',
        ),
      );
    }
    return TrackList(tracks: hidden, header: header, headerBleeds: true);
  }
}

// ==========================================
// TRACK LIST
// ==========================================
class _CollectionActions extends ConsumerWidget {
  final List<MusicTrack> tracks;
  final String source;
  final Color accent;
  final Playlist? playlist;

  const _CollectionActions({
    required this.tracks,
    required this.source,
    required this.accent,
    this.playlist,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.read(audioPlayerProvider.notifier);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CollectionPlayButton(tracks: tracks, source: source, accent: accent),
        const SizedBox(width: 12),
        CollectionShuffleButton(tracks: tracks, source: source),
        const SizedBox(width: 4),
        PopupMenuButton<String>(
          tooltip: 'More playlist actions',
          onSelected: (value) async {
            if (value == 'next') player.insertAllNext(tracks);
            if (value == 'queue') player.addAllToQueue(tracks);
            if (value == 'pin' && playlist != null) {
              await ref
                  .read(libraryControllerProvider.notifier)
                  .togglePlaylistPin(playlist!.id);
            }
            if (value == 'edit' && playlist != null) {
              await PlaylistEditDialog.show(context, playlist!);
            }
            if (value == 'delete' && playlist != null) {
              if (!context.mounted) return;
              await deletePlaylistWithConfirmation(context, ref, playlist!);
            }
            if (value == 'share' && playlist != null) {
              try {
                final result = await sharePlaylist(playlist!);
                await Clipboard.setData(ClipboardData(text: result.url));
                if (context.mounted) {
                  final omitted = playlist!.tracks.length - result.shared;
                  showToast(
                    context,
                    omitted == 0
                        ? 'Playlist link copied'
                        : 'Link copied · $omitted local song${omitted == 1 ? '' : 's'} omitted',
                  );
                }
              } catch (error) {
                if (context.mounted) {
                  showToast(
                    context,
                    error is StateError
                        ? error.message
                        : "Couldn't share this playlist",
                  );
                }
              }
            }
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'next', child: Text('Play next')),
            const PopupMenuItem(value: 'queue', child: Text('Add to queue')),
            if (playlist != null) const PopupMenuDivider(),
            if (playlist != null)
              PopupMenuItem(
                value: 'pin',
                child: Text(playlist!.pinned ? 'Unpin from top' : 'Pin to top'),
              ),
            if (playlist != null)
              const PopupMenuItem(
                value: 'edit',
                child: Text('Edit playlist details'),
              ),
            if (playlist != null)
              const PopupMenuItem(
                value: 'share',
                child: Text('Copy playlist link'),
              ),
            if (playlist != null) const PopupMenuDivider(),
            if (playlist != null)
              const PopupMenuItem(
                value: 'delete',
                child: Text('Delete playlist'),
              ),
          ],
          child: const Padding(
            padding: EdgeInsets.all(8),
            child: Icon(
              LucideIcons.ellipsis,
              size: 22,
              color: AppConstants.textSecondary,
            ),
          ),
        ),
      ],
    );
  }
}

class _Recommendations extends ConsumerWidget {
  final String source;

  const _Recommendations({required this.source});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recommendations = ref.watch(recommendationsProvider(source));
    final player = ref.watch(audioPlayerProvider);
    final accent = ref.watch(dynamicThemeProvider.select((t) => t.accentColor));

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 28, 12, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Divider(color: AppConstants.border),
          const SizedBox(height: 14),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Recommended for this collection',
                  style: TextStyle(
                    fontSize: AppFont.title,
                    fontWeight: FontWeight.w700,
                    color: AppConstants.textPrimary,
                  ),
                ),
              ),
              recommendations.when(
                loading: () => const SizedBox(width: 28, height: 28),
                error: (_, _) => const SizedBox.shrink(),
                data: (tracks) => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (tracks.isNotEmpty)
                      TextButton(
                        onPressed: () => ref
                            .read(audioPlayerProvider.notifier)
                            .addAllToQueue(tracks),
                        child: const Text('Add to queue'),
                      ),
                    IconButton(
                      tooltip: 'Refresh recommendations',
                      icon: const Icon(LucideIcons.refreshCw, size: 17),
                      onPressed: () => ref
                          .read(recommendationRoundProvider(source).notifier)
                          .state++,
                    ),
                  ],
                ),
              ),
            ],
          ),
          recommendations.when(
            loading: () => const SkeletonRows(
              count: 3,
              artSize: 40,
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
            error: (_, _) => const SizedBox.shrink(),
            data: (tracks) {
              if (tracks.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'No recommendations found yet.',
                    style: TextStyle(color: AppConstants.textTertiary),
                  ),
                );
              }
              final liked = ref.watch(
                libraryControllerProvider.select(
                  (s) => s.likedTracks.map((t) => t.id).toSet(),
                ),
              );
              return Column(
                children: [
                  for (var i = 0; i < tracks.length; i++)
                    _TrackRow(
                      number: i + 1,
                      track: tracks[i],
                      queue: tracks,
                      source: source,
                      isCurrent: player.currentTrack?.id == tracks[i].id,
                      isPlaying:
                          player.currentTrack?.id == tracks[i].id &&
                          player.isPlaying,
                      isLiked: liked.contains(tracks[i].id),
                      accent: accent,
                      showAlbum: true,
                    ),
                ],
              );
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Autoplay similar songs'),
            subtitle: const Text(
              'Keep playing recommendations when this collection ends',
            ),
            value: player.autoplay,
            onChanged: ref.read(audioPlayerProvider.notifier).setAutoplay,
          ),
        ],
      ),
    );
  }
}

class TrackList extends ConsumerWidget {
  final List<MusicTrack> tracks;
  final String? playlistId;
  final String? source;
  final Widget? footer;

  /// Scrolls with the list, above the column titles.
  final Widget? header;

  /// Whether [header] spans the page's full width instead of the list's.
  final bool headerBleeds;

  const TrackList({
    super.key,
    required this.tracks,
    this.playlistId,
    this.source,
    this.footer,
    this.header,
    this.headerBleeds = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentId = ref.watch(
      audioPlayerProvider.select((p) => p.currentTrack?.id),
    );
    final isPlaying = ref.watch(audioPlayerProvider.select((p) => p.isPlaying));
    final liked = ref.watch(
      libraryControllerProvider.select((s) => s.likedTracks),
    );
    final accent = ref.watch(dynamicThemeProvider.select((t) => t.accentColor));
    final likedIds = liked.map((t) => t.id).toSet();
    final scale = context.uiScale;

    const headerStyle = TextStyle(
      fontSize: AppFont.small,
      fontWeight: FontWeight.w500,
      color: AppConstants.textTertiary,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final showAlbum = constraints.maxWidth > 640;
        Widget inset(Widget child) => Padding(
          padding: EdgeInsets.symmetric(horizontal: 20 * scale),
          child: child,
        );
        return ListView.builder(
          padding: EdgeInsets.only(bottom: 24 * scale),
          itemCount:
              tracks.length +
              1 +
              (footer == null ? 0 : 1) +
              (header == null ? 0 : 1),
          itemBuilder: (context, index) {
            if (header != null) {
              if (index == 0) return headerBleeds ? header! : inset(header!);
              index--;
            }
            if (index == 0) {
              return inset(
                Container(
                  height: 36 * scale,
                  margin: EdgeInsets.only(bottom: 6 * scale),
                  padding: EdgeInsets.symmetric(horizontal: 12 * scale),
                  decoration: const BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: AppConstants.border),
                    ),
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 28 * scale,
                        child: const Text('#', style: headerStyle),
                      ),
                      SizedBox(width: 12 * scale),
                      const Expanded(
                        flex: 5,
                        child: Text('Title', style: headerStyle),
                      ),
                      if (showAlbum)
                        const Expanded(
                          flex: 3,
                          child: Text('Album', style: headerStyle),
                        ),
                      SizedBox(width: 40 * scale),
                      SizedBox(
                        width: 48 * scale,
                        child: const Align(
                          alignment: Alignment.centerRight,
                          child: Icon(
                            LucideIcons.clock3,
                            size: 14,
                            color: AppConstants.textTertiary,
                          ),
                        ),
                      ),
                      SizedBox(width: 40 * scale),
                    ],
                  ),
                ),
              );
            }

            if (index > tracks.length) return inset(footer!);

            final track = tracks[index - 1];
            final isCurrent = track.id == currentId;
            return inset(
              _TrackRow(
                number: index,
                track: track,
                queue: tracks,
                isCurrent: isCurrent,
                isPlaying: isCurrent && isPlaying,
                isLiked: likedIds.contains(track.id),
                accent: accent,
                showAlbum: showAlbum,
                playlistId: playlistId,
                source: source,
              ),
            );
          },
        );
      },
    );
  }
}

class _TrackRow extends ConsumerStatefulWidget {
  final int number;
  final MusicTrack track;
  final List<MusicTrack> queue;
  final bool isCurrent;
  final bool isPlaying;
  final bool isLiked;
  final Color accent;
  final bool showAlbum;
  final String? playlistId;
  final String? source;

  const _TrackRow({
    required this.number,
    required this.track,
    required this.queue,
    required this.isCurrent,
    required this.isPlaying,
    required this.isLiked,
    required this.accent,
    required this.showAlbum,
    this.playlistId,
    this.source,
  });

  @override
  ConsumerState<_TrackRow> createState() => _TrackRowState();
}

class _TrackRowState extends ConsumerState<_TrackRow> with _HoverPrefetch {
  void _onPrimaryTap() {
    if (widget.isCurrent) {
      ref.read(audioPlayerProvider.notifier).togglePlayPause();
    } else {
      _play(ref, widget.track, widget.queue, source: widget.source);
    }
  }

  void _showMenu(Offset position) => showTrackMenu(
    context: context,
    ref: ref,
    track: widget.track,
    position: position,
    playlistId: widget.playlistId,
  );

  @override
  Widget build(BuildContext context) {
    final titleColor = widget.isCurrent
        ? widget.accent
        : AppConstants.textPrimary;
    final scale = context.uiScale;

    final Widget leading;
    if (_hovered) {
      leading = Icon(
        widget.isPlaying ? LucideIcons.pause : LucideIcons.play,
        size: 15 * scale,
        color: AppConstants.textPrimary,
      );
    } else if (widget.isCurrent) {
      leading = Align(
        alignment: Alignment.centerLeft,
        child: PlayingBars(playing: widget.isPlaying, color: widget.accent),
      );
    } else {
      leading = Text(
        '${widget.number}',
        style: TextStyle(
          fontSize: AppFont.caption,
          color: widget.isCurrent ? widget.accent : AppConstants.textTertiary,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      );
    }

    return Pressable(
      onHover: (hovered) => _onHover(hovered, widget.track),
      onPressed: _onPrimaryTap,
      onSecondaryTap: (position) => _showMenu(position),
      label: widget.track.title,
      builder: (context, _) => Container(
        height: 56 * scale,
        padding: EdgeInsets.symmetric(horizontal: 12 * scale),
        decoration: BoxDecoration(
          color: _hovered ? AppConstants.hover : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 28 * scale,
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(onTap: _onPrimaryTap, child: leading),
              ),
            ),
            SizedBox(width: 12 * scale),
            Expanded(
              flex: 5,
              child: Row(
                children: [
                  Artwork(
                    url: widget.track.artUrl,
                    size: 40 * scale,
                    radius: 4,
                  ),
                  SizedBox(width: 12 * scale),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.track.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: AppFont.body,
                            fontWeight: FontWeight.w500,
                            color: titleColor,
                          ),
                        ),
                        const SizedBox(height: 2),
                        ArtistLink(track: widget.track),
                      ],
                    ),
                  ),
                  SizedBox(width: 16 * scale),
                ],
              ),
            ),
            if (widget.showAlbum)
              Expanded(
                flex: 3,
                child: Text(
                  widget.track.album,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: AppFont.caption,
                    color: AppConstants.textSecondary,
                  ),
                ),
              ),
            SizedBox(
              width: 40 * scale,
              child: _hovered || widget.isLiked
                  ? HeartPop(
                      liked: widget.isLiked,
                      child: IconAction(
                        icon: LucideIcons.heart,
                        size: 16,
                        tooltip: widget.isLiked
                            ? 'Remove from Liked songs'
                            : 'Save to Liked songs',
                        color: widget.isLiked ? AppConstants.liked : null,
                        onPressed: () => ref
                            .read(libraryControllerProvider.notifier)
                            .toggleLikeTrack(widget.track),
                      ),
                    )
                  : null,
            ),
            SizedBox(
              width: 48 * scale,
              child: Text(
                formatDuration(widget.track.duration),
                textAlign: TextAlign.right,
                style: const TextStyle(
                  fontSize: AppFont.caption,
                  color: AppConstants.textTertiary,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
            SizedBox(
              width: 40 * scale,
              child: _hovered
                  ? Builder(
                      builder: (btnContext) => IconAction(
                        icon: LucideIcons.ellipsis,
                        size: 16,
                        tooltip: 'More',
                        onPressed: () {
                          final box =
                              btnContext.findRenderObject() as RenderBox;
                          _showMenu(
                            box.localToGlobal(box.size.bottomLeft(Offset.zero)),
                          );
                        },
                      ),
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// The playlist's cover; click it to choose a picture from the PC.
class _PlaylistCover extends ConsumerStatefulWidget {
  final Playlist playlist;
  const _PlaylistCover({required this.playlist});

  @override
  ConsumerState<_PlaylistCover> createState() => _PlaylistCoverState();
}

class _PlaylistCoverState extends ConsumerState<_PlaylistCover> {
  bool _hovered = false;

  Future<void> _pick() async {
    try {
      final cover = await pickPlaylistCover();
      if (cover == null) return;
      await ref
          .read(libraryControllerProvider.notifier)
          .updatePlaylist(widget.playlist.id, customCoverUrl: cover);
    } catch (e) {
      if (mounted) showToast(context, "Couldn't use that picture");
    }
  }

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onHover: (hovered) => setState(() => _hovered = hovered),
      onPressed: _pick,
      label: 'Choose a cover picture',
      builder: (context, _) => Tooltip(
        message: 'Choose a cover picture',
        waitDuration: const Duration(milliseconds: 500),
        child: Stack(
          children: [
            Artwork(
              url: widget.playlist.displayCoverUrl,
              size: collectionCoverSize,
              radius: 8,
            ),
            Positioned.fill(
              child: AnimatedOpacity(
                opacity: _hovered ? 1 : 0,
                duration: const Duration(milliseconds: 140),
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.55),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        LucideIcons.imagePlus,
                        size: 34,
                        color: AppConstants.textPrimary,
                      ),
                      SizedBox(height: 8),
                      Text(
                        'Choose picture',
                        style: TextStyle(
                          fontSize: AppFont.caption,
                          fontWeight: FontWeight.w600,
                          color: AppConstants.textPrimary,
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
    );
  }
}

/// Home: new albums and singles from followed artists and the artists
/// played most.
class _NewReleasesShelf extends ConsumerWidget {
  const _NewReleasesShelf();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final releases = ref.watch(newReleasesProvider).value ?? const [];
    if (releases.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(32, 0, 32, 12),
            child: Text(
              'New releases for you',
              style: TextStyle(
                fontSize: AppFont.heading,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
                color: AppConstants.textPrimary,
              ),
            ),
          ),
          SizedBox(
            height: 254,
            child: HorizontalShelf(
              padding: const EdgeInsets.symmetric(horizontal: 22),
              itemCount: releases.length,
              spacing: 4,
              itemBuilder: (_, i) => _ReleaseCard(release: releases[i]),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReleaseCard extends ConsumerStatefulWidget {
  final NewRelease release;
  const _ReleaseCard({required this.release});

  @override
  ConsumerState<_ReleaseCard> createState() => _ReleaseCardState();
}

class _ReleaseCardState extends ConsumerState<_ReleaseCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final album = widget.release.album;
    final type = switch (album.type) {
      'single' => 'Single',
      'ep' => 'EP',
      _ => 'Album',
    };
    return Pressable(
      onHover: (hovered) => setState(() => _hovered = hovered),
      onPressed: () => openAlbum(ref, album.deezerId),
      label: album.title,
      builder: (context, _) => AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        width: 204,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: _hovered ? AppConstants.hover : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Artwork(url: album.coverUrl, size: 184, radius: 8),
            const SizedBox(height: 8),
            Text(
              album.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: AppFont.caption,
                fontWeight: FontWeight.w600,
                color: AppConstants.textPrimary,
              ),
            ),
            Text(
              '$type · ${widget.release.artistName}',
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
    );
  }
}
