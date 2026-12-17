import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/artist_controller.dart';
import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/core/theme/dynamic_theme_provider.dart';
import 'package:ascent_core/presentation/ui.dart';
import 'package:ascent_core/presentation/music_map.dart';
import 'package:ascent_core/application/discovery_controller.dart';

import 'album_page.dart';

import 'package:ascent_core/domain/models/artist_profile.dart';
import 'package:ascent_core/domain/models/music_track.dart';

import '../shell_state.dart';
import '../widgets/collection_header.dart';
import '../widgets/track_tile.dart';

/// Opens [artist]'s page in the current tab (closing the now-playing screen
/// or anything else opened above the tabs).
void openArtist(WidgetRef ref, ArtistRef artist) {
  rootNavigatorKey.currentState?.popUntil((route) => route.isFirst);
  final tab = ref.read(shellTabProvider);
  tabNavigatorKeys[tab]?.currentState?.push(
    MaterialPageRoute(builder: (_) => ArtistPage(artist: artist)),
  );
}

void openArtistOf(WidgetRef ref, MusicTrack track) =>
    openArtist(ref, artistRefOf(track));

String _compact(int n) => NumberFormat.compact().format(n);

/// An artist's page: photo and stats, popular songs, discography, similar
/// artists and a short bio.
class ArtistPage extends ConsumerWidget {
  final ArtistRef artist;

  const ArtistPage({super.key, required this.artist});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(artistProfileProvider(artist));
    return ScrollControllerScope(
      builder: (context, scroll) => Scaffold(
        appBar: CollectionAppBar(
          controller: scroll,
          title: artist.name,
          coverUrl: profile.value?.pictureUrl,
        ),
        extendBodyBehindAppBar: true,
        body: profile.when(
          loading: () => const SkeletonPulse(
            child: Column(
              children: [
                AspectRatio(
                  aspectRatio: 1.15,
                  child: SkeletonBox(height: double.infinity, radius: 0),
                ),
                SizedBox(height: 16),
                SkeletonRow(),
                SkeletonRow(),
                SkeletonRow(),
                SkeletonRow(),
              ],
            ),
          ),
          error: (_, _) => const EmptyState(
            icon: LucideIcons.wifiOff,
            title: "Couldn't load this artist",
            message: 'Check your connection and try again.',
          ),
          data: (profile) => profile == null
              ? EmptyState(
                  icon: LucideIcons.userX,
                  title: 'No profile for ${artist.name}',
                  message: "This artist isn't in the catalog.",
                )
              : _ArtistBody(profile: profile, scroll: scroll),
        ),
      ),
    );
  }
}

class _ArtistBody extends ConsumerWidget {
  final ArtistProfile profile;
  final ScrollController scroll;

  const _ArtistBody({required this.profile, required this.scroll});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final details = ref
        .watch(
          artistDetailsProvider((
            deezerId: profile.deezerId,
            name: profile.name,
          )),
        )
        .value;
    final (tone: _, :accent) = watchCoverColors(ref, profile.pictureUrl);
    final player = ref.read(audioPlayerProvider.notifier);
    final source = 'artist:${profile.deezerId}';

    final stats = [
      if (details?.monthlyListeners != null)
        '${details!.monthlyListeners} monthly listeners',
      if (profile.deezerFans != null && profile.deezerFans! > 0)
        '${_compact(profile.deezerFans!)} fans',
    ];
    final facts = [
      if (details?.type != null && details!.type != 'Other') details.type!,
      if (details?.area != null) details!.area!,
      if (details?.beginYear != null)
        details!.endYear != null
            ? '${details.beginYear}–${details.endYear}'
            : 'Since ${details.beginYear}',
    ];

    return ListView(
      controller: scroll,
      padding: EdgeInsets.zero,
      children: [
        AspectRatio(
          aspectRatio: 1.15,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (profile.pictureUrl != null)
                CachedNetworkImage(
                  imageUrl: profile.pictureUrl!,
                  fit: BoxFit.cover,
                  errorWidget: (_, _, _) =>
                      Container(color: AppConstants.surfaceRaised),
                )
              else
                Container(color: AppConstants.surfaceRaised),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const [0, 0.3, 1],
                    colors: [
                      Colors.black.withOpacity(0.35),
                      Colors.transparent,
                      AppConstants.background,
                    ],
                  ),
                ),
              ),
              Positioned(
                left: 20,
                right: 20,
                bottom: 12,
                child: Text(
                  profile.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.heroTitle,
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (stats.isNotEmpty)
                Text(
                  stats.join(' · '),
                  style: const TextStyle(
                    fontSize: AppFont.body,
                    fontWeight: FontWeight.w600,
                    color: AppConstants.textSecondary,
                  ),
                ),
              if (facts.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  facts.join(' · '),
                  style: const TextStyle(
                    fontSize: AppFont.caption,
                    color: AppConstants.textTertiary,
                  ),
                ),
              ],
              if (details?.genres.isNotEmpty ?? false) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [for (final genre in details!.genres) _Chip(genre)],
                ),
              ],
              const SizedBox(height: 14),
              _FollowButton(profile: profile),
              if (profile.topTracks.isNotEmpty) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    PillButton(
                      label: 'Play',
                      icon: LucideIcons.play,
                      primary: true,
                      color: accent,
                      onPressed: () =>
                          player.playAll(profile.topTracks, source: source),
                    ),
                    const SizedBox(width: 8),
                    PillButton(
                      label: 'Shuffle',
                      icon: LucideIcons.shuffle,
                      onPressed: () => player.playAll(
                        profile.topTracks,
                        source: source,
                        shuffle: true,
                      ),
                    ),
                    const SizedBox(width: 8),
                    PillButton(
                      label: 'Radio',
                      icon: LucideIcons.radio,
                      onPressed: () => player.startRadio(
                        profile.topTracks,
                        id: 'artist:${profile.deezerId}',
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        if (profile.topTracks.isNotEmpty) ...[
          const _SectionTitle('Popular'),
          for (final track in profile.topTracks)
            TrackTile(track: track, queue: profile.topTracks, source: source),
        ],
        if (profile.albums.isNotEmpty) _Discography(albums: profile.albums),
        if (profile.related.isNotEmpty)
          MusicMap(
            profile: profile,
            margin: const EdgeInsets.fromLTRB(20, 28, 20, 4),
            onArtistTap: (artist) => openArtist(ref, artist),
          ),
        if (profile.related.isNotEmpty) _Related(artists: profile.related),
        if (details != null && !details.isEmpty) _About(details: details),
        SizedBox(height: bottomInset(context)),
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  final String label;
  const _Chip(this.label);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.06),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontSize: AppFont.small,
          color: AppConstants.textSecondary,
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String title;
  const _SectionTitle(this.title);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 28, 20, 10),
      child: Text(title, style: AppText.sectionTitle),
    );
  }
}

class _Discography extends ConsumerWidget {
  final List<ArtistAlbum> albums;

  const _Discography({required this.albums});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionTitle('Discography'),
        SizedBox(
          height: 196,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: albums.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (_, i) {
              final album = albums[i];
              final type = switch (album.type) {
                'single' => 'Single',
                'ep' => 'EP',
                'compile' => 'Compilation',
                _ => 'Album',
              };
              final heroTag = 'discography-$i-${album.deezerId}';
              return GestureDetector(
                onTap: () => openAlbumPage(
                  context,
                  album.deezerId,
                  coverUrl: album.coverUrl,
                  heroTag: heroTag,
                ),
                child: SizedBox(
                  width: 136,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Hero(
                        tag: heroTag,
                        child: Artwork(
                          url: album.coverUrl,
                          size: 136,
                          radius: 6,
                        ),
                      ),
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
                        [?album.year?.toString(), type].join(' · '),
                        style: const TextStyle(
                          fontSize: AppFont.small,
                          color: AppConstants.textTertiary,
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
    );
  }
}

class _Related extends ConsumerWidget {
  final List<ArtistSummary> artists;

  const _Related({required this.artists});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionTitle('Fans also like'),
        SizedBox(
          height: 156,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: artists.length,
            separatorBuilder: (_, _) => const SizedBox(width: 14),
            itemBuilder: (_, i) {
              final artist = artists[i];
              return GestureDetector(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => ArtistPage(
                      artist: (deezerId: artist.deezerId, name: artist.name),
                    ),
                  ),
                ),
                child: SizedBox(
                  width: 110,
                  child: Column(
                    children: [
                      ClipOval(
                        child: SizedBox(
                          width: 104,
                          height: 104,
                          child: artist.pictureUrl == null
                              ? Container(color: AppConstants.surfaceRaised)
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
    );
  }
}

class _About extends StatelessWidget {
  final ArtistDetails details;

  const _About({required this.details});

  static const _device = MethodChannel('ascent/device');

  @override
  Widget build(BuildContext context) {
    final links = [
      if (details.spotifyUrl != null) ('Spotify', details.spotifyUrl!),
      if (details.wikipediaUrl != null) ('Wikipedia', details.wikipediaUrl!),
      if (details.website != null) ('Website', details.website!),
      if (details.instagram != null) ('Instagram', details.instagram!),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _SectionTitle('About'),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 20),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.04),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (details.bio != null)
                Text(
                  details.bio!,
                  style: const TextStyle(
                    fontSize: AppFont.body,
                    height: 1.5,
                    color: AppConstants.textSecondary,
                  ),
                ),
              if (links.isNotEmpty) ...[
                if (details.bio != null) const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (label, url) in links)
                      PillButton(
                        label: label,
                        icon: LucideIcons.externalLink,
                        onPressed: () => _device
                            .invokeMethod('openUrl', {'url': url})
                            .catchError((_) => null),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Above search results: the artist the search is for, if it names one.
class ArtistSearchCard extends ConsumerWidget {
  final String query;

  const ArtistSearchCard({super.key, required this.query});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final artist = ref.watch(artistSearchMatchProvider(query)).value;
    if (artist == null) return const SizedBox.shrink();
    return InkWell(
      onTap: () =>
          openArtist(ref, (deezerId: artist.deezerId, name: artist.name)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            ClipOval(
              child: SizedBox(
                width: 56,
                height: 56,
                child: artist.pictureUrl == null
                    ? Container(color: AppConstants.surfaceRaised)
                    : CachedNetworkImage(
                        imageUrl: artist.pictureUrl!,
                        fit: BoxFit.cover,
                        errorWidget: (_, _, _) =>
                            Container(color: AppConstants.surfaceRaised),
                      ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    artist.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppFont.title,
                      fontWeight: FontWeight.w700,
                      color: AppConstants.textPrimary,
                    ),
                  ),
                  Text(
                    [
                      'Artist',
                      if (artist.fans != null && artist.fans! > 0)
                        '${_compact(artist.fans!)} fans',
                    ].join(' · '),
                    style: const TextStyle(
                      fontSize: AppFont.caption,
                      color: AppConstants.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              LucideIcons.chevronRight,
              size: 18,
              color: AppConstants.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}

class _FollowButton extends ConsumerWidget {
  final ArtistProfile profile;
  const _FollowButton({required this.profile});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final following = ref.watch(
      followProvider.select(
        (list) => list.any((a) => a.deezerId == profile.deezerId),
      ),
    );
    return PillButton(
      label: following ? 'Following' : 'Follow',
      icon: following ? LucideIcons.userCheck : LucideIcons.userPlus,
      onPressed: () => ref
          .read(followProvider.notifier)
          .toggle(
            ArtistSummary(
              deezerId: profile.deezerId,
              name: profile.name,
              pictureUrl: profile.pictureUrl,
              fans: profile.deezerFans,
            ),
          ),
    );
  }
}

