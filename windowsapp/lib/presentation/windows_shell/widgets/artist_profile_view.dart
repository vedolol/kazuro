import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/artist_controller.dart';
import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/core/theme/dynamic_theme_provider.dart';

import '../../../core/theme/horizontal_shelf.dart';

import 'package:ascent_core/presentation/ui.dart';
import 'package:ascent_core/presentation/music_map.dart';
import 'package:ascent_core/application/discovery_controller.dart';


import 'package:ascent_core/domain/models/artist_profile.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:ascent_core/application/artist_credits.dart';

import 'center_stage_view.dart';
import 'collection_header.dart';

/// An artist's page: photo and stats, popular songs, discography, similar
/// artists and a short bio.
class ArtistProfileView extends ConsumerWidget {
  const ArtistProfileView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final artist = ref.watch(openArtistProvider);
    if (artist == null) {
      return const EmptyState(icon: LucideIcons.user, title: 'No artist');
    }
    final profile = ref.watch(artistProfileProvider(artist));
    return profile.when(
      loading: () => const CollectionSkeleton(round: true),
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
          : _ArtistPage(profile: profile),
    );
  }
}

class _ArtistPage extends ConsumerWidget {
  final ArtistProfile profile;

  const _ArtistPage({required this.profile});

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
    final source = 'artist:${profile.deezerId}';
    return TrackList(
      tracks: profile.topTracks,
      source: source,
      headerBleeds: true,
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Header(profile: profile, details: details, source: source),
          if (profile.topTracks.isNotEmpty)
            const _SectionTitle(
              'Popular',
              padding: EdgeInsets.fromLTRB(32, 8, 32, 4),
            ),
        ],
      ),
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (profile.albums.isNotEmpty) _Discography(albums: profile.albums),
          if (profile.related.isNotEmpty)
            MusicMap(
              profile: profile,
              margin: const EdgeInsets.fromLTRB(32, 28, 32, 4),
              onArtistTap: (artist) => openArtist(ref, artist),
            ),
          if (profile.related.isNotEmpty) _Related(artists: profile.related),
          if (details != null && !details.isEmpty)
            _About(profile: profile, details: details),
        ],
      ),
    );
  }
}

String _compact(int n) => NumberFormat.compact().format(n);

class _Header extends ConsumerWidget {
  final ArtistProfile profile;
  final ArtistDetails? details;
  final String source;

  const _Header({
    required this.profile,
    required this.details,
    required this.source,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final picture = profile.pictureUrl;
    final colors = picture == null
        ? null
        : ref.watch(coverColorsProvider(picture)).value;
    final Color accent =
        colors?.accentColor ??
        ref.watch(dynamicThemeProvider.select((t) => t.accentColor));
    final player = ref.read(audioPlayerProvider.notifier);
    final details = this.details;
    // Only full albums: Deezer's own count includes singles and EPs
    final albumCount = profile.albums.where((a) => a.type == 'album').length;

    final stats = <({String value, String label})>[
      if (details?.monthlyListeners != null)
        (value: details!.monthlyListeners!, label: 'monthly listeners'),
      if (profile.deezerFans != null && profile.deezerFans! > 0)
        (value: _compact(profile.deezerFans!), label: 'fans'),
      if (albumCount > 0)
        (value: '$albumCount', label: albumCount == 1 ? 'album' : 'albums'),
    ];
    final facts = [
      if (details?.type != null && details!.type != 'Other') details.type!,
      if (details?.area != null) details!.area!,
      if (details?.beginYear != null)
        details!.endYear != null
            ? '${details.beginYear}–${details.endYear}'
            : 'Since ${details.beginYear}',
    ];

    return HeroBackdrop(
      color: colors?.dominantColor,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(32, 36, 32, 20),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.45),
                    blurRadius: 32,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: ClipOval(
                child: SizedBox(
                  width: 200,
                  height: 200,
                  child: profile.pictureUrl == null
                      ? Container(
                          color: AppConstants.surfaceRaised,
                          child: const Icon(
                            LucideIcons.user,
                            size: 56,
                            color: AppConstants.textTertiary,
                          ),
                        )
                      : CachedNetworkImage(
                          imageUrl: profile.pictureUrl!,
                          fit: BoxFit.cover,
                          errorWidget: (_, _, _) =>
                              Container(color: AppConstants.surfaceRaised),
                        ),
                ),
              ),
            ),
            const SizedBox(width: 28),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('ARTIST', style: AppText.overline),
                  const SizedBox(height: 8),
                  Text(
                    profile.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.heroTitle,
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 22,
                    runSpacing: 6,
                    children: [
                      for (final stat in stats)
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: stat.value,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: AppConstants.textPrimary,
                                ),
                              ),
                              TextSpan(text: ' ${stat.label}'),
                            ],
                          ),
                          style: const TextStyle(
                            fontSize: AppFont.body,
                            color: AppConstants.textSecondary,
                          ),
                        ),
                    ],
                  ),
                  if (facts.isNotEmpty ||
                      (details?.genres.isNotEmpty ?? false)) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (facts.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: Text(
                              facts.join(' · '),
                              style: const TextStyle(
                                fontSize: AppFont.caption,
                                color: AppConstants.textTertiary,
                              ),
                            ),
                          ),
                        for (final genre in details?.genres ?? const <String>[])
                          _Chip(genre),
                      ],
                    ),
                  ],
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      if (profile.topTracks.isNotEmpty) ...[
                        CollectionPlayButton(
                          tracks: profile.topTracks,
                          source: source,
                          accent: accent,
                        ),
                        const SizedBox(width: 12),
                        CollectionShuffleButton(
                          tracks: profile.topTracks,
                          source: source,
                        ),
                        IconAction(
                          icon: LucideIcons.radio,
                          size: 22,
                          tooltip: 'Start radio',
                          onPressed: () => player.startRadio(
                            profile.topTracks,
                            id: 'artist:${profile.deezerId}',
                          ),
                        ),
                        const SizedBox(width: 12),
                      ],
                      _FollowButton(profile: profile),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  final String label;
  const _Chip(this.label);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.06),
        borderRadius: BorderRadius.circular(10),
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
  final EdgeInsets padding;

  const _SectionTitle(
    this.title, {
    this.padding = const EdgeInsets.fromLTRB(12, 32, 12, 12),
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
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
          height: 206,
          child: HorizontalShelf(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            itemCount: albums.length,
            spacing: 6,
            itemBuilder: (_, i) {
              final album = albums[i];
              final type = switch (album.type) {
                'single' => 'Single',
                'ep' => 'EP',
                'compile' => 'Compilation',
                _ => 'Album',
              };
              return _HoverCard(
                width: 156,
                onTap: () => openAlbum(ref, album.deezerId),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Artwork(url: album.coverUrl, size: 140, radius: 6),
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
                    const SizedBox(height: 2),
                    Text(
                      [?album.year?.toString(), type].join(' · '),
                      style: const TextStyle(
                        fontSize: AppFont.small,
                        color: AppConstants.textTertiary,
                      ),
                    ),
                  ],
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
          height: 186,
          child: HorizontalShelf(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            itemCount: artists.length,
            spacing: 6,
            itemBuilder: (_, i) {
              final artist = artists[i];
              return _HoverCard(
                width: 140,
                onTap: () => openArtist(ref, (
                  deezerId: artist.deezerId,
                  name: artist.name,
                )),
                child: Column(
                  children: [
                    ClipOval(
                      child: SizedBox(
                        width: 120,
                        height: 120,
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
                    const SizedBox(height: 10),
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
                    if (artist.fans != null && artist.fans! > 0)
                      Text(
                        '${_compact(artist.fans!)} fans',
                        style: const TextStyle(
                          fontSize: AppFont.small,
                          color: AppConstants.textTertiary,
                        ),
                      ),
                  ],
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
  final ArtistProfile profile;
  final ArtistDetails details;

  const _About({required this.profile, required this.details});

  /// Opens a web page in the default browser.
  static void _open(String url) {
    if (!url.startsWith('https://') && !url.startsWith('http://')) return;
    Process.run('rundll32', ['url.dll,FileProtocolHandler', url]);
  }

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
          margin: const EdgeInsets.symmetric(horizontal: 12),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.03),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppConstants.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (details.bio != null)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: Text(
                    details.bio!,
                    style: const TextStyle(
                      fontSize: AppFont.body,
                      height: 1.55,
                      color: AppConstants.textSecondary,
                    ),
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
                        onPressed: () => _open(url),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
    );
  }
}

class _HoverCard extends StatefulWidget {
  final double width;
  final Widget child;
  final VoidCallback onTap;

  const _HoverCard({
    required this.width,
    required this.child,
    required this.onTap,
  });

  @override
  State<_HoverCard> createState() => _HoverCardState();
}

class _HoverCardState extends State<_HoverCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final card = Pressable(
      onHover: (hovered) => setState(() => _hovered = hovered),
      onPressed: widget.onTap,
      builder: (context, _) => AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        width: widget.width,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: _hovered ? AppConstants.hover : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: widget.child,
      ),
    );
    return card;
  }
}

/// A song's artists ("A, B, C"); clicking a name opens that artist's page.
class ArtistLink extends ConsumerStatefulWidget {
  final MusicTrack track;
  final double fontSize;
  final VoidCallback? onOpen;

  const ArtistLink({
    super.key,
    required this.track,
    this.fontSize = AppFont.caption,
    this.onOpen,
  });

  @override
  ConsumerState<ArtistLink> createState() => _ArtistLinkState();
}

class _ArtistLinkState extends ConsumerState<ArtistLink> {
  /// The artist under the mouse.
  int? _hovered;
  final List<TapGestureRecognizer> _taps = [];

  @override
  void dispose() {
    for (final tap in _taps) {
      tap.dispose();
    }
    super.dispose();
  }

  void _open(List<SongArtist> artists, int index) {
    widget.onOpen?.call();
    if (artists.length == 1) {
      openArtistOf(ref, widget.track);
    } else {
      final artist = artists[index];
      openArtist(ref, (deezerId: artist.id, name: artist.name));
    }
  }

  @override
  Widget build(BuildContext context) {
    final artists = watchArtists(ref, widget.track);
    final clickable = widget.track.source != TrackSource.localFile;
    while (_taps.length < artists.length) {
      _taps.add(TapGestureRecognizer());
    }
    TextStyle style(bool hovered) => TextStyle(
      fontSize: widget.fontSize,
      color: hovered ? AppConstants.textPrimary : AppConstants.textSecondary,
      decoration: hovered ? TextDecoration.underline : null,
      decorationColor: AppConstants.textPrimary,
    );
    return Text.rich(
      TextSpan(
        children: [
          for (var i = 0; i < artists.length; i++) ...[
            if (i > 0) TextSpan(text: ', ', style: style(false)),
            TextSpan(
              text: artists[i].name,
              style: style(clickable && _hovered == i),
              mouseCursor: clickable
                  ? SystemMouseCursors.click
                  : MouseCursor.defer,
              onEnter: clickable ? (_) => setState(() => _hovered = i) : null,
              onExit: clickable ? (_) => setState(() => _hovered = null) : null,
              recognizer: clickable
                  ? (_taps[i]..onTap = () => _open(artists, i))
                  : null,
            ),
          ],
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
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
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Align(
        alignment: Alignment.centerLeft,
        child: _HoverCard(
          width: 360,
          onTap: () =>
              openArtist(ref, (deezerId: artist.deezerId, name: artist.name)),
          child: Row(
            children: [
              ClipOval(
                child: SizedBox(
                  width: 64,
                  height: 64,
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
                    const SizedBox(height: 2),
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

