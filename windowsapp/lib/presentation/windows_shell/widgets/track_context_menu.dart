import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/artist_controller.dart';
import 'package:ascent_core/application/audio_player_controller.dart';

import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/core/utils/share_links.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:ascent_core/application/discovery_controller.dart';
import 'package:ascent_core/application/artist_credits.dart';
import 'package:ascent_core/presentation/local_metadata_dialog.dart';

import 'add_to_playlist_dialog.dart';
import 'credits_dialog.dart';
import 'download_dialog.dart';

enum _TrackAction {
  playNext,
  addToQueue,
  like,
  addToPlaylist,
  removeFromPlaylist,
  goToArtist,
  goToAlbum,
  radio,
  credits,
  editDetails,
  downloadMp3,
  copyLink,
  copyName,
  hide,
}

/// A shareable link for [track] on the share domain, which opens the song
/// in the app (see core/utils/share_links.dart).
String? trackLink(MusicTrack track) => shareLinkFor(track);

/// Small confirmation at the bottom of the window.
void showToast(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(
            fontSize: AppFont.caption,
            color: AppConstants.textPrimary,
          ),
        ),
        behavior: SnackBarBehavior.floating,
        width: 340,
        duration: const Duration(seconds: 2),
        backgroundColor: AppConstants.surfaceRaised,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: const BorderSide(color: AppConstants.border),
        ),
      ),
    );
}

/// Right-click menu for a song.
///
/// [inList] adds queue actions (not useful for the song already playing),
/// [playlistId] adds "Remove from this playlist", and [onLeave] runs before
/// navigating elsewhere (e.g. to close full screen).
Future<void> showTrackMenu({
  required BuildContext context,
  required WidgetRef ref,
  required MusicTrack track,
  required Offset position,
  bool inList = true,
  String? playlistId,
  VoidCallback? onLeave,
}) async {
  final library = ref.read(libraryControllerProvider);
  final isLiked = library.isTrackLiked(track);
  final isHidden = library.isTrackHidden(track);
  final link = trackLink(track);

  PopupMenuEntry<_TrackAction> item(
    _TrackAction action,
    IconData icon,
    String label, {
    bool enabled = true,
  }) {
    return PopupMenuItem(
      value: action,
      height: 36,
      enabled: enabled,
      child: Row(
        children: [
          Icon(
            icon,
            size: 15,
            color: enabled
                ? AppConstants.textSecondary
                : AppConstants.textTertiary,
          ),
          const SizedBox(width: 12),
          Text(
            label,
            style: TextStyle(
              color: enabled
                  ? AppConstants.textPrimary
                  : AppConstants.textTertiary,
            ),
          ),
        ],
      ),
    );
  }

  const divider = PopupMenuDivider(height: 9);

  final action = await showMenu<_TrackAction>(
    context: context,
    position: RelativeRect.fromLTRB(
      position.dx,
      position.dy,
      position.dx,
      position.dy,
    ),
    constraints: const BoxConstraints(minWidth: 220),
    items: [
      if (inList) ...[
        item(_TrackAction.playNext, LucideIcons.listStart, 'Play next'),
        item(_TrackAction.addToQueue, LucideIcons.listEnd, 'Add to queue'),
        divider,
      ],
      item(
        _TrackAction.like,
        LucideIcons.heart,
        isLiked ? 'Remove from Liked songs' : 'Save to Liked songs',
      ),
      item(
        _TrackAction.addToPlaylist,
        LucideIcons.listPlus,
        'Add to playlist…',
      ),
      if (playlistId != null)
        item(
          _TrackAction.removeFromPlaylist,
          LucideIcons.listX,
          'Remove from this playlist',
        ),
      divider,
      item(_TrackAction.radio, LucideIcons.radio, 'Start radio'),
      item(_TrackAction.goToArtist, LucideIcons.user, 'Go to artist'),
      if (albumIdOf(track) != null)
        item(_TrackAction.goToAlbum, LucideIcons.disc3, 'Go to album'),
      item(_TrackAction.credits, LucideIcons.fileText, 'Show credits'),
      if (track.localFilePath != null)
        item(
          _TrackAction.editDetails,
          LucideIcons.pencil,
          'Edit song details…',
        ),
      item(_TrackAction.downloadMp3, LucideIcons.download, 'Download…'),
      item(
        _TrackAction.copyLink,
        LucideIcons.link,
        'Copy song link',
        enabled: link != null,
      ),
      item(_TrackAction.copyName, LucideIcons.copy, 'Copy song name'),
      divider,
      item(
        _TrackAction.hide,
        isHidden ? LucideIcons.eye : LucideIcons.eyeOff,
        isHidden ? 'Show this song again' : 'Hide this song',
      ),
    ],
  );
  if (action == null || !context.mounted) return;

  final player = ref.read(audioPlayerProvider.notifier);
  final libraryCtrl = ref.read(libraryControllerProvider.notifier);
  switch (action) {
    case _TrackAction.playNext:
      player.insertNextInQueue(track);
      showToast(context, 'Playing next');
    case _TrackAction.addToQueue:
      player.addToQueue(track);
      showToast(context, 'Added to queue');
    case _TrackAction.like:
      libraryCtrl.toggleLikeTrack(track);
      showToast(
        context,
        isLiked ? 'Removed from Liked songs' : 'Saved to Liked songs',
      );
    case _TrackAction.addToPlaylist:
      AddToPlaylistDialog.show(context, track);
    case _TrackAction.removeFromPlaylist:
      libraryCtrl.removeTrackFromPlaylist(playlistId!, track.id);
    case _TrackAction.goToArtist:
      onLeave?.call();
      openArtistOf(ref, track);
    case _TrackAction.goToAlbum:
      onLeave?.call();
      openAlbum(ref, albumIdOf(track)!);
    case _TrackAction.radio:
      showToast(context, 'Starting radio…');
      await player.startRadio([track], id: track.id);
    case _TrackAction.credits:
      await CreditsDialog.show(context, track);
    case _TrackAction.editDetails:
      await LocalMetadataDialog.show(context, ref, track);
    case _TrackAction.downloadMp3:
      await DownloadDialog.show(context, track);
    case _TrackAction.copyLink:
      await Clipboard.setData(ClipboardData(text: link!));
      if (context.mounted) showToast(context, 'Link copied');
    case _TrackAction.copyName:
      await Clipboard.setData(
        ClipboardData(
          text:
              '${artistNamesOf(track, ref.read(artistCreditsProvider))} – ${track.title}',
        ),
      );
      if (context.mounted) showToast(context, 'Song name copied');
    case _TrackAction.hide:
      await libraryCtrl.toggleHideTrack(track);
      if (!isHidden &&
          ref.read(audioPlayerProvider).currentTrack?.id == track.id)
        await player.next();
      if (context.mounted) {
        showToast(
          context,
          isHidden
              ? 'This song will show up again'
              : 'Hidden. Bring it back from Hidden songs',
        );
      }
  }
}
