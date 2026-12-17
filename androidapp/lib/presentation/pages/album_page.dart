import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/application/discovery_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/presentation/ui.dart';
import 'package:ascent_core/domain/models/artist_profile.dart';

import '../shell_state.dart';
import '../widgets/collection_header.dart';
import '../widgets/track_tile.dart';
import 'artist_page.dart';

final _albumProvider = FutureProvider.family<AlbumDetails?, int>(
  (ref, id) => ref.read(discoveryServiceProvider).loadAlbum(id),
);

/// Opens an album's page in the current tab. With [coverUrl] the cover shows
/// right away; [heroTag] (also on the tapped cover) flies it into place.
void openAlbumPage(
  BuildContext context,
  int albumId, {
  String? coverUrl,
  Object? heroTag,
}) {
  Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) =>
          AlbumPage(albumId: albumId, coverUrl: coverUrl, heroTag: heroTag),
    ),
  );
}

/// An album: cover, details and its songs.
class AlbumPage extends ConsumerWidget {
  final int albumId;
  final String? coverUrl;
  final Object? heroTag;

  const AlbumPage({
    super.key,
    required this.albumId,
    this.coverUrl,
    this.heroTag,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final album = ref.watch(_albumProvider(albumId));
    final loaded = album.value;
    final cover = loaded?.coverUrl ?? coverUrl;

    Widget coverOf(double size) {
      final art = Artwork(url: cover, size: size, radius: 8);
      return heroTag == null ? art : Hero(tag: heroTag!, child: art);
    }

    return ScrollControllerScope(
      builder: (context, scroll) => Scaffold(
        extendBodyBehindAppBar: true,
        appBar: CollectionAppBar(
          controller: scroll,
          title: loaded?.title ?? '',
          coverUrl: cover,
        ),
        body: album.when(
          loading: () => CustomScrollView(
            physics: const NeverScrollableScrollPhysics(),
            slivers: [
              SliverToBoxAdapter(
                child: CollectionHeader(
                  cover: coverOf,
                  coverUrl: cover,
                  title: '',
                  loading: true,
                ),
              ),
              const SliverToBoxAdapter(child: SkeletonRows(count: 6)),
            ],
          ),
          error: (_, _) => const EmptyState(
            icon: LucideIcons.wifiOff,
            title: "Couldn't load this album",
            message: 'Check your connection and try again.',
          ),
          data: (album) => album == null
              ? const EmptyState(
                  icon: LucideIcons.disc3,
                  title: 'Album not found',
                )
              : _AlbumBody(album: album, scroll: scroll, cover: coverOf),
        ),
      ),
    );
  }
}

class _AlbumBody extends ConsumerWidget {
  final AlbumDetails album;
  final ScrollController scroll;
  final Widget Function(double size) cover;

  const _AlbumBody({
    required this.album,
    required this.scroll,
    required this.cover,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.read(audioPlayerProvider.notifier);
    final source = 'album:${album.deezerId}';
    final type = switch (album.type) {
      'single' => 'Single',
      'ep' => 'EP',
      'compile' => 'Compilation',
      _ => 'Album',
    };

    return CustomScrollView(
      controller: scroll,
      slivers: [
        SliverToBoxAdapter(
          child: CollectionHeader(
            cover: cover,
            coverUrl: album.coverUrl,
            title: album.title,
            subtitle: GestureDetector(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ArtistPage(
                    artist: (deezerId: album.artistId, name: album.artistName),
                  ),
                ),
              ),
              child: Text(
                album.artistName,
                style: const TextStyle(
                  fontSize: AppFont.bodyLarge,
                  fontWeight: FontWeight.w700,
                  color: AppConstants.textPrimary,
                ),
              ),
            ),
            details: [
              type,
              if (album.year != null) '${album.year}',
              songCount(album.tracks.length),
              formatLength(album.totalDuration),
            ],
            note: album.label == null || album.label!.isEmpty
                ? null
                : Text(
                    album.label!,
                    style: const TextStyle(
                      fontSize: AppFont.caption,
                      color: AppConstants.textTertiary,
                    ),
                  ),
            actions: album.tracks.isEmpty
                ? null
                : (accent) => PlayShuffleButtons(
                    accent: accent,
                    onPlay: () => player.playAll(album.tracks, source: source),
                    onShuffle: () => player.playAll(
                      album.tracks,
                      source: source,
                      shuffle: true,
                    ),
                    trailing: IconButton(
                      icon: const Icon(LucideIcons.radio, size: 22),
                      tooltip: 'Start radio',
                      onPressed: () => player.startRadio(
                        album.tracks.take(10).toList(),
                        id: source,
                      ),
                    ),
                  ),
          ),
        ),
        SliverList.builder(
          itemCount: album.tracks.length,
          itemBuilder: (_, i) => TrackTile(
            track: album.tracks[i],
            queue: album.tracks,
            source: source,
          ),
        ),
        SliverToBoxAdapter(child: SizedBox(height: bottomInset(context))),
      ],
    );
  }
}
