import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_core/application/offline_manager.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/presentation/ui.dart';
import 'package:ascent_core/core/utils/share_links.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:ascent_core/domain/models/playlist.dart';

import 'playlist_edit_dialog.dart';

const _shareChannel = MethodChannel('ascent/share');

void _toast(BuildContext context, String message) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
}

/// Downloads the songs of [tracks] that aren't downloaded yet, saying
/// when it starts and how it went.
void downloadForOffline(
  BuildContext context,
  WidgetRef ref,
  List<MusicTrack> tracks,
) {
  final offline = ref.read(offlineManagerProvider);
  final remaining = [
    for (final track in tracks)
      if (!offline.isDownloaded(track.id)) track,
  ];
  if (remaining.isEmpty) return;
  final messenger = ScaffoldMessenger.maybeOf(context);
  String songs(int count) => '$count song${count == 1 ? '' : 's'}';
  _toast(context, 'Downloading ${songs(remaining.length)}…');
  unawaited(
    ref.read(offlineManagerProvider.notifier).downloadAll(remaining).then((
      missing,
    ) {
      if (messenger == null || !messenger.mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              missing == 0
                  ? 'Downloaded ${songs(remaining.length)}'
                  : "Couldn't download ${songs(missing)} · tap download to try again",
            ),
          ),
        );
    }),
  );
}

/// Full playlist actions on Android. Returns true when the playlist was
/// deleted, so the caller can close its page.
Future<bool> showPlaylistActions({
  required BuildContext context,
  required WidgetRef ref,
  required Playlist playlist,
}) async {
  final offline = ref.read(offlineManagerProvider);
  final downloadable = [
    for (final track in playlist.tracks)
      if (track.source != TrackSource.localFile) track,
  ];
  final notDownloaded = downloadable
      .where((track) => !offline.isDownloaded(track.id))
      .length;
  final allDownloaded = downloadable.isNotEmpty && notDownloaded == 0;
  final choice = await showModalBottomSheet<String>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: AppConstants.surfaceRaised,
    builder: (sheetContext) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
              child: Row(
                children: [
                  Artwork(url: playlist.displayCoverUrl, size: 52, radius: 6),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          playlist.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: AppFont.title,
                            fontWeight: FontWeight.w600,
                            color: AppConstants.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${playlist.tracks.length} ${playlist.tracks.length == 1 ? 'song' : 'songs'}',
                          style: const TextStyle(
                            fontSize: AppFont.caption,
                            color: AppConstants.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: AppConstants.border),
            _PlaylistMenuTile(
              icon: LucideIcons.play,
              label: 'Play',
              value: 'play',
            ),
            _PlaylistMenuTile(
              icon: LucideIcons.shuffle,
              label: 'Shuffle',
              value: 'shuffle',
            ),
            _PlaylistMenuTile(
              icon: LucideIcons.listStart,
              label: 'Play next',
              value: 'next',
            ),
            _PlaylistMenuTile(
              icon: LucideIcons.listEnd,
              label: 'Add to queue',
              value: 'queue',
            ),
            const Divider(height: 1, color: AppConstants.border),
            _PlaylistMenuTile(
              icon: LucideIcons.pin,
              label: playlist.pinned ? 'Unpin from top' : 'Pin to top',
              value: 'pin',
            ),
            if (downloadable.isNotEmpty)
              _PlaylistMenuTile(
                icon: allDownloaded
                    ? LucideIcons.circleCheck
                    : LucideIcons.download,
                label: allDownloaded
                    ? 'Remove downloads'
                    : notDownloaded < downloadable.length
                    ? 'Download the other $notDownloaded'
                    : 'Download for offline',
                value: 'offline',
              ),
            _PlaylistMenuTile(
              icon: LucideIcons.pencil,
              label: 'Edit details',
              value: 'edit',
            ),
            _PlaylistMenuTile(
              icon: LucideIcons.share2,
              label: 'Share playlist',
              value: 'share',
            ),
            _PlaylistMenuTile(
              icon: LucideIcons.trash2,
              label: 'Delete playlist',
              value: 'delete',
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    ),
  );
  if (choice == null || !context.mounted) return false;

  final player = ref.read(audioPlayerProvider.notifier);
  final library = ref.read(libraryControllerProvider.notifier);
  final source = 'playlist:${playlist.id}';
  switch (choice) {
    case 'play':
      player.playAll(playlist.tracks, source: source);
    case 'shuffle':
      player.playAll(playlist.tracks, source: source, shuffle: true);
    case 'next':
      player.insertAllNext(playlist.tracks);
      _toast(context, 'Playing after the current song');
    case 'queue':
      player.addAllToQueue(playlist.tracks);
      _toast(context, 'Added to queue');
    case 'pin':
      await library.togglePlaylistPin(playlist.id);
    case 'offline':
      if (allDownloaded) {
        for (final track in downloadable) {
          await ref.read(offlineManagerProvider.notifier).remove(track);
        }
        _toast(context, 'Downloads removed');
      } else {
        downloadForOffline(context, ref, downloadable);
      }
    case 'edit':
      await showPlaylistEditDialog(context, playlist);
    case 'share':
      try {
        final result = await sharePlaylist(playlist);
        await _shareChannel.invokeMethod('text', {
          'text': result.url,
          'subject': playlist.name,
        });
        final omitted = playlist.tracks.length - result.shared;
        if (omitted > 0 && context.mounted) {
          _toast(
            context,
            '$omitted local song${omitted == 1 ? '' : 's'} omitted from the link',
          );
        }
      } catch (error) {
        if (context.mounted) {
          _toast(
            context,
            error is StateError
                ? error.message
                : "Couldn't share this playlist",
          );
        }
      }
    case 'delete':
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Delete playlist?'),
          content: Text(
            '"${playlist.name}" will be removed. The songs stay in your library.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Delete'),
            ),
          ],
        ),
      );
      if (confirmed == true) {
        await library.deletePlaylist(playlist.id);
        return true;
      }
  }
  return false;
}

class _PlaylistMenuTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _PlaylistMenuTile({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon, size: 20, color: AppConstants.textSecondary),
      title: Text(
        label,
        style: const TextStyle(
          fontSize: AppFont.bodyLarge,
          color: AppConstants.textPrimary,
        ),
      ),
      minTileHeight: 50,
      contentPadding: const EdgeInsets.symmetric(horizontal: 24),
      onTap: () => Navigator.of(context).pop(value),
    );
  }
}
