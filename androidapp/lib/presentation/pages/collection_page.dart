import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_core/application/offline_manager.dart';
import 'package:ascent_core/application/recommendations.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/presentation/ui.dart';
import 'package:ascent_core/core/utils/share_links.dart';
import 'package:ascent_core/domain/models/music_track.dart';

import '../shell_state.dart';
import '../widgets/collection_header.dart';
import '../widgets/playlist_actions.dart';
import '../widgets/playlist_edit_dialog.dart';
import '../widgets/track_tile.dart';

enum CollectionKind { liked, local, hidden, playlist, offline }

const _shareChannel = MethodChannel('ascent/share');

/// A list of songs from the library: Liked songs, Local files, Hidden songs
/// or a playlist.
class CollectionPage extends ConsumerWidget {
  final CollectionKind kind;
  final String? playlistId;

  const CollectionPage({super.key, required this.kind, this.playlistId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryControllerProvider);
    final offline = ref.watch(offlineManagerProvider);
    final libraryCtrl = ref.read(libraryControllerProvider.notifier);
    final playlist = kind == CollectionKind.playlist
        ? library.playlists.where((p) => p.id == playlistId).firstOrNull
        : null;

    final (
      String title,
      List<MusicTrack> tracks,
      Widget emptyState,
    ) = switch (kind) {
      CollectionKind.liked => (
        'Liked songs',
        library.likedTracks,
        const EmptyState(
          icon: LucideIcons.heart,
          title: 'Songs you like will appear here',
          message: 'Tap the heart on any song to save it.',
        ),
      ),
      CollectionKind.local => (
        'Local files',
        library.localTracks,
        const EmptyState(
          icon: LucideIcons.folder,
          title: 'No local files yet',
          message: 'Add music files from your phone.',
        ),
      ),
      CollectionKind.hidden => (
        'Hidden songs',
        library.hiddenTracks,
        const EmptyState(icon: LucideIcons.eyeOff, title: 'No hidden songs'),
      ),
      CollectionKind.offline => (
        'Offline downloads',
        offline.tracks,
        const EmptyState(
          icon: LucideIcons.download,
          title: 'No downloads yet',
          message:
              'Download a playlist or Liked songs to listen without internet.',
        ),
      ),
      CollectionKind.playlist => (
        playlist?.name ?? 'Playlist',
        playlist?.tracks ?? const <MusicTrack>[],
        const EmptyState(
          icon: LucideIcons.listMusic,
          title: 'This playlist is empty',
          message: 'Use the ⋯ menu on any song to add it here.',
        ),
      ),
    };

    // A deleted playlist: nothing left to show
    if (kind == CollectionKind.playlist && playlist == null) {
      return const Scaffold(
        body: EmptyState(
          icon: LucideIcons.listMusic,
          title: 'Playlist not found',
        ),
      );
    }

    final player = ref.read(audioPlayerProvider.notifier);
    final source = switch (kind) {
      CollectionKind.liked => 'liked',
      CollectionKind.playlist => 'playlist:${playlist!.id}',
      _ => null,
    };
    final downloadable = [
      for (final track in tracks)
        if (track.source != TrackSource.localFile) track,
    ];
    final notDownloaded = downloadable
        .where((track) => !offline.isDownloaded(track.id))
        .length;
    final allDownloaded = downloadable.isNotEmpty && notDownloaded == 0;
    final downloading = downloadable.any(
      (track) => offline.isDownloading(track.id),
    );
    void play({bool shuffle = false}) {
      player.playAll(tracks, source: source, shuffle: shuffle);
    }

    final coverUrl = playlist?.displayCoverUrl;
    final (IconData coverIcon, Color color) = switch (kind) {
      CollectionKind.liked => (LucideIcons.heart, AppConstants.liked),
      CollectionKind.local => (LucideIcons.folder, AppConstants.info),
      CollectionKind.offline => (LucideIcons.download, AppConstants.success),
      CollectionKind.hidden => (LucideIcons.eyeOff, AppConstants.slate),
      CollectionKind.playlist => (LucideIcons.listMusic, AppConstants.slate),
    };

    return ScrollControllerScope(
      builder: (context, scroll) => Scaffold(
        extendBodyBehindAppBar: true,
        appBar: CollectionAppBar(
          controller: scroll,
          title: title,
          coverUrl: coverUrl,
          color: color,
          actions: [
            if ((kind == CollectionKind.playlist ||
                    kind == CollectionKind.liked) &&
                downloadable.isNotEmpty)
              IconButton(
                icon: downloading
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        allDownloaded
                            ? LucideIcons.circleCheck
                            : LucideIcons.download,
                      ),
                tooltip: allDownloaded
                    ? 'Remove downloads'
                    : notDownloaded < downloadable.length
                    ? 'Download the other $notDownloaded'
                    : 'Download for offline',
                onPressed: downloading
                    ? null
                    : () async {
                        if (allDownloaded) {
                          for (final track in downloadable) {
                            await ref
                                .read(offlineManagerProvider.notifier)
                                .remove(track);
                          }
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Downloads removed'),
                              ),
                            );
                          }
                        } else {
                          downloadForOffline(context, ref, downloadable);
                        }
                      },
              ),
            if (kind == CollectionKind.offline && tracks.isNotEmpty)
              IconButton(
                icon: const Icon(LucideIcons.trash2),
                tooltip: 'Clear all downloads',
                onPressed: () async {
                  await ref.read(offlineManagerProvider.notifier).clearAll();
                },
              ),
            if (kind == CollectionKind.local)
              IconButton(
                icon: const Icon(LucideIcons.filePlus),
                tooltip: 'Add files',
                onPressed: libraryCtrl.pickAndImportLocalFiles,
              ),
            if ((tracks.isNotEmpty && kind != CollectionKind.hidden) ||
                kind == CollectionKind.playlist)
              PopupMenuButton<String>(
                icon: const Icon(LucideIcons.ellipsisVertical),
                onSelected: (choice) async {
                  if (choice == 'next') {
                    player.insertAllNext(tracks);
                  } else if (choice == 'queue') {
                    player.addAllToQueue(tracks);
                  } else if (choice == 'pin') {
                    await libraryCtrl.togglePlaylistPin(playlist!.id);
                  } else if (choice == 'edit') {
                    await showPlaylistEditDialog(context, playlist!);
                  } else if (choice == 'delete') {
                    final confirmed = await showDialog<bool>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: const Text('Delete playlist?'),
                        content: Text(
                          '"${playlist!.name}" will be removed. The songs stay in your library.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.of(c).pop(false),
                            child: const Text('Cancel'),
                          ),
                          TextButton(
                            onPressed: () => Navigator.of(c).pop(true),
                            child: const Text('Delete'),
                          ),
                        ],
                      ),
                    );
                    if (confirmed == true && context.mounted) {
                      Navigator.of(context).pop();
                      libraryCtrl.deletePlaylist(playlist!.id);
                    }
                  } else if (choice == 'share') {
                    try {
                      final result = await sharePlaylist(playlist!);
                      await _shareChannel.invokeMethod('text', {
                        'text': result.url,
                        'subject': playlist.name,
                      });
                      final omitted = playlist.tracks.length - result.shared;
                      if (omitted > 0 && context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              '$omitted local song${omitted == 1 ? '' : 's'} omitted from the link',
                            ),
                          ),
                        );
                      }
                    } catch (error) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              error is StateError
                                  ? error.message
                                  : "Couldn't share this playlist",
                            ),
                          ),
                        );
                      }
                    }
                  }
                },
                itemBuilder: (_) => [
                  if (tracks.isNotEmpty) ...const [
                    PopupMenuItem(value: 'next', child: Text('Play next')),
                    PopupMenuItem(value: 'queue', child: Text('Add to queue')),
                  ],
                  if (kind == CollectionKind.playlist) ...[
                    const PopupMenuDivider(),
                    PopupMenuItem(
                      value: 'pin',
                      child: Text(
                        playlist!.pinned ? 'Unpin from top' : 'Pin to top',
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'edit',
                      child: Text('Edit playlist details'),
                    ),
                    PopupMenuItem(
                      value: 'share',
                      child: Text('Share playlist'),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: Text('Delete playlist'),
                    ),
                  ],
                ],
              ),
          ],
        ),
        body: CustomScrollView(
          controller: scroll,
          slivers: [
            SliverToBoxAdapter(
              child: CollectionHeader(
                cover: (size) => coverUrl != null
                    ? Artwork(url: coverUrl, size: size, radius: 8)
                    : IconCover(
                        icon: coverIcon,
                        color: color,
                        size: size,
                        radius: 8,
                      ),
                coverUrl: coverUrl,
                color: color,
                title: title,
                details: [
                  songCount(tracks.length),
                  formatLength(totalDuration(tracks)),
                ],
                description: playlist?.description,
                note: kind == CollectionKind.hidden && tracks.isNotEmpty
                    ? const Text(
                        'Left out of search and home, and skipped when playing. Long-press a song to show it again.',
                        style: TextStyle(
                          fontSize: AppFont.caption,
                          color: AppConstants.textTertiary,
                        ),
                      )
                    : null,
                actions: tracks.isEmpty || kind == CollectionKind.hidden
                    ? null
                    : (accent) => PlayShuffleButtons(
                        accent: accent,
                        onPlay: play,
                        onShuffle: () => play(shuffle: true),
                      ),
              ),
            ),
            if (tracks.isEmpty)
              SliverFillRemaining(hasScrollBody: false, child: emptyState)
            else
              SliverList.builder(
                itemCount: tracks.length,
                itemBuilder: (_, i) => TrackTile(
                  track: tracks[i],
                  queue: tracks,
                  playlistId: playlistId,
                  source: source,
                ),
              ),
            if (source != null && tracks.isNotEmpty)
              SliverToBoxAdapter(child: _Recommendations(source: source)),
            SliverToBoxAdapter(child: SizedBox(height: bottomInset(context))),
          ],
        ),
      ),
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

    return Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Divider(height: 1, color: AppConstants.border),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 8, 6),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Recommended for this collection',
                    style: TextStyle(
                      fontSize: AppFont.heading,
                      fontWeight: FontWeight.w700,
                      color: AppConstants.textPrimary,
                    ),
                  ),
                ),
                recommendations.when(
                  loading: () => const SizedBox(width: 48, height: 48),
                  error: (_, _) => const SizedBox.shrink(),
                  data: (tracks) => IconButton(
                    icon: const Icon(LucideIcons.refreshCw, size: 20),
                    tooltip: 'Refresh recommendations',
                    onPressed: () => ref
                        .read(recommendationRoundProvider(source).notifier)
                        .state++,
                  ),
                ),
              ],
            ),
          ),
          recommendations.when(
            loading: () => const SkeletonRows(count: 3),
            error: (_, _) => const SizedBox.shrink(),
            data: (tracks) {
              if (tracks.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.fromLTRB(20, 8, 20, 20),
                  child: Text(
                    'No recommendations found yet.',
                    style: TextStyle(color: AppConstants.textTertiary),
                  ),
                );
              }
              return Column(
                children: [
                  for (final track in tracks)
                    TrackTile(track: track, queue: tracks, source: source),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 8,
                    ),
                    child: OutlinedButton.icon(
                      onPressed: () => ref
                          .read(audioPlayerProvider.notifier)
                          .addAllToQueue(tracks),
                      icon: const Icon(LucideIcons.listPlus, size: 18),
                      label: const Text('Add recommendations to queue'),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 20),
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
