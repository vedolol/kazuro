import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/core/utils/share_links.dart';
import 'package:ascent_core/domain/models/playlist.dart';

import 'playlist_edit_dialog.dart';
import 'track_context_menu.dart';

enum _PlaylistAction {
  open,
  play,
  shuffle,
  playNext,
  addToQueue,
  pin,
  edit,
  share,
  delete,
}

/// The full playlist menu used by the sidebar and playlist pages.
Future<void> showPlaylistContextMenu({
  required BuildContext context,
  required WidgetRef ref,
  required Playlist playlist,
  required Offset position,
}) async {
  PopupMenuEntry<_PlaylistAction> item(
    _PlaylistAction action,
    IconData icon,
    String label,
  ) {
    return PopupMenuItem(
      value: action,
      height: 36,
      child: Row(
        children: [
          Icon(icon, size: 15, color: AppConstants.textSecondary),
          const SizedBox(width: 12),
          Text(label, style: const TextStyle(color: AppConstants.textPrimary)),
        ],
      ),
    );
  }

  const divider = PopupMenuDivider(height: 9);
  final action = await showMenu<_PlaylistAction>(
    context: context,
    position: RelativeRect.fromLTRB(
      position.dx,
      position.dy,
      position.dx,
      position.dy,
    ),
    constraints: const BoxConstraints(minWidth: 220),
    items: [
      item(_PlaylistAction.open, LucideIcons.listMusic, 'Open playlist'),
      item(_PlaylistAction.play, LucideIcons.play, 'Play'),
      item(_PlaylistAction.shuffle, LucideIcons.shuffle, 'Shuffle'),
      divider,
      item(_PlaylistAction.playNext, LucideIcons.listStart, 'Play next'),
      item(_PlaylistAction.addToQueue, LucideIcons.listEnd, 'Add to queue'),
      divider,
      item(
        _PlaylistAction.pin,
        LucideIcons.pin,
        playlist.pinned ? 'Unpin from top' : 'Pin to top',
      ),
      item(_PlaylistAction.edit, LucideIcons.pencil, 'Edit details…'),
      item(_PlaylistAction.share, LucideIcons.link, 'Copy playlist link'),
      divider,
      item(_PlaylistAction.delete, LucideIcons.trash2, 'Delete playlist'),
    ],
  );
  if (action == null || !context.mounted) return;

  final player = ref.read(audioPlayerProvider.notifier);
  final library = ref.read(libraryControllerProvider.notifier);
  switch (action) {
    case _PlaylistAction.open:
      library.navigateTo(ActiveView.playlistDetail, playlistId: playlist.id);
    case _PlaylistAction.play:
      player.playAll(playlist.tracks, source: 'playlist:${playlist.id}');
    case _PlaylistAction.shuffle:
      player.playAll(
        playlist.tracks,
        source: 'playlist:${playlist.id}',
        shuffle: true,
      );
    case _PlaylistAction.playNext:
      player.insertAllNext(playlist.tracks);
      showToast(context, 'Playing after the current song');
    case _PlaylistAction.addToQueue:
      player.addAllToQueue(playlist.tracks);
      showToast(context, 'Added to queue');
    case _PlaylistAction.pin:
      await library.togglePlaylistPin(playlist.id);
    case _PlaylistAction.edit:
      await PlaylistEditDialog.show(context, playlist);
    case _PlaylistAction.share:
      try {
        final result = await sharePlaylist(playlist);
        await Clipboard.setData(ClipboardData(text: result.url));
        if (context.mounted) {
          final omitted = playlist.tracks.length - result.shared;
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
    case _PlaylistAction.delete:
      await deletePlaylistWithConfirmation(context, ref, playlist);
  }
}

Future<void> deletePlaylistWithConfirmation(
  BuildContext context,
  WidgetRef ref,
  Playlist playlist,
) async {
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
    await ref
        .read(libraryControllerProvider.notifier)
        .deletePlaylist(playlist.id);
  }
}
