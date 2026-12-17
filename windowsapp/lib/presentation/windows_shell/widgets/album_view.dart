import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/artist_controller.dart';
import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/application/discovery_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/presentation/ui.dart';
import 'package:ascent_core/domain/models/artist_profile.dart';

import 'center_stage_view.dart';
import 'collection_header.dart';

/// An album's page: cover, details and its songs.
class AlbumView extends ConsumerWidget {
  const AlbumView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = ref.watch(openAlbumProvider);
    if (id == null) {
      return const EmptyState(icon: LucideIcons.disc3, title: 'No album');
    }
    return ref
        .watch(albumProvider(id))
        .when(
          loading: () => const CollectionSkeleton(),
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
              : TrackList(
                  tracks: album.tracks,
                  source: 'album:${album.deezerId}',
                  header: _AlbumHeader(album: album),
                  headerBleeds: true,
                ),
        );
  }
}

class _AlbumHeader extends ConsumerWidget {
  final AlbumDetails album;

  const _AlbumHeader({required this.album});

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

    return CollectionHeader(
      cover: Artwork(url: album.coverUrl, size: collectionCoverSize, radius: 8),
      coverUrl: album.coverUrl,
      kind: type,
      title: album.title,
      description: album.genres.isEmpty ? null : album.genres.join(', '),
      details: CollectionDetails(
        leading: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: () => openArtist(ref, (
              deezerId: album.artistId,
              name: album.artistName,
            )),
            child: Text(
              album.artistName,
              style: const TextStyle(
                fontSize: AppFont.body,
                fontWeight: FontWeight.w700,
                color: AppConstants.textPrimary,
              ),
            ),
          ),
        ),
        parts: [
          if (album.year != null) '${album.year}',
          songCount(album.tracks.length),
          formatLength(album.totalDuration),
          if (album.label != null) album.label!,
        ],
      ),
      actions: album.tracks.isEmpty
          ? null
          : (accent) => Row(
              children: [
                CollectionPlayButton(
                  tracks: album.tracks,
                  source: source,
                  accent: accent,
                ),
                const SizedBox(width: 12),
                CollectionShuffleButton(tracks: album.tracks, source: source),
                IconAction(
                  icon: LucideIcons.radio,
                  size: 22,
                  tooltip: 'Start radio',
                  onPressed: () => player.startRadio(
                    album.tracks.take(10).toList(),
                    id: source,
                  ),
                ),
              ],
            ),
    );
  }
}
