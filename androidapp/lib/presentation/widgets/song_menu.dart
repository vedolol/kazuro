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

import '../pages/artist_page.dart';

import 'package:ascent_core/application/discovery_controller.dart';
import 'package:ascent_core/application/artist_credits.dart';
import 'package:ascent_core/presentation/local_metadata_dialog.dart';

import '../pages/album_page.dart';
import '../shell_state.dart';
import 'add_to_playlist_dialog.dart';
import 'discovery_widgets.dart';
import 'download_speed_sheet.dart';

const _shareChannel = MethodChannel('ascent/share');

String _speedLabel(double value) => value == value.roundToDouble()
    ? '${value.toInt()}×'
    : '${value.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '')}×';

/// Short confirmation at the bottom of the screen.
void showToast(BuildContext context, String message) {
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
}

/// Song actions in a bottom sheet (long-press or ⋯ on any song).
///
/// [inList] adds queue actions (not useful for the song already playing) and
/// [playlistId] adds "Remove from this playlist".
Future<void> showSongMenu({
  required BuildContext context,
  required WidgetRef ref,
  required MusicTrack track,
  bool inList = true,
  String? playlistId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (sheetContext) => _SongMenu(
      track: track,
      inList: inList,
      playlistId: playlistId,
      hostContext: context,
    ),
  );
}

class _SongMenu extends ConsumerWidget {
  final MusicTrack track;
  final bool inList;
  final String? playlistId;

  /// The page that opened the menu (still mounted after the sheet closes),
  /// used for toasts and dialogs.
  final BuildContext hostContext;

  const _SongMenu({
    required this.track,
    required this.inList,
    required this.playlistId,
    required this.hostContext,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryControllerProvider);
    final offline = ref.watch(offlineManagerProvider);
    final isLiked = library.isTrackLiked(track);
    final isHidden = library.isTrackHidden(track);
    final isOffline = offline.isDownloaded(track.id);
    final isDownloading = offline.isDownloading(track.id);
    final link = shareLinkFor(track);
    final artists = watchArtistNames(ref, track);
    final player = ref.read(audioPlayerProvider.notifier);
    final playerState = ref.read(audioPlayerProvider);
    final libraryCtrl = ref.read(libraryControllerProvider.notifier);

    void done(String? toast) {
      Navigator.of(context).pop();
      if (toast != null && hostContext.mounted) showToast(hostContext, toast);
    }

    Widget item(IconData icon, String label, VoidCallback? onTap) => ListTile(
      leading: Icon(
        icon,
        size: 20,
        color: onTap == null
            ? AppConstants.textTertiary
            : AppConstants.textSecondary,
      ),
      title: Text(
        label,
        style: TextStyle(
          fontSize: AppFont.bodyLarge,
          color: onTap == null
              ? AppConstants.textTertiary
              : AppConstants.textPrimary,
        ),
      ),
      onTap: onTap,
      minTileHeight: 50,
      contentPadding: const EdgeInsets.symmetric(horizontal: 24),
    );

    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
              child: Row(
                children: [
                  Artwork(url: track.artUrl, size: 52, radius: 6),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          track.title,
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
                          artists,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: AppFont.body,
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
            if (inList) ...[
              item(LucideIcons.listStart, 'Play next', () {
                player.insertNextInQueue(track);
                done('Playing next');
              }),
              item(LucideIcons.listEnd, 'Add to queue', () {
                player.addToQueue(track);
                done('Added to queue');
              }),
            ],
            item(
              LucideIcons.heart,
              isLiked ? 'Remove from Liked songs' : 'Save to Liked songs',
              () {
                libraryCtrl.toggleLikeTrack(track);
                done(
                  isLiked ? 'Removed from Liked songs' : 'Saved to Liked songs',
                );
              },
            ),
            item(LucideIcons.listPlus, 'Add to playlist…', () {
              done(null);
              if (hostContext.mounted)
                AddToPlaylistDialog.show(hostContext, track);
            }),
            if (playlistId != null)
              item(LucideIcons.listX, 'Remove from this playlist', () {
                libraryCtrl.removeTrackFromPlaylist(playlistId!, track.id);
                done('Removed from playlist');
              }),
            if (track.source != TrackSource.localFile)
              item(
                isOffline ? LucideIcons.circleCheck : LucideIcons.download,
                isDownloading
                    ? 'Downloading…'
                    : isOffline
                    ? 'Remove download'
                    : 'Download for offline',
                isDownloading
                    ? null
                    : () {
                        if (isOffline) {
                          ref
                              .read(offlineManagerProvider.notifier)
                              .remove(track);
                          done('Download removed');
                        } else {
                          ref
                              .read(offlineManagerProvider.notifier)
                              .downloadTrack(track);
                          done('Downloading for offline');
                        }
                      },
              ),
            if (track.source != TrackSource.localFile)
              item(
                LucideIcons.gauge,
                'Download at speed…',
                isDownloading
                    ? null
                    : () async {
                        done(null);
                        if (!hostContext.mounted) return;
                        final choice = await showDownloadSpeedSheet(
                          hostContext,
                          title: track.title,
                          initialSpeed: playerState.speed,
                          initialKeepPitch: playerState.preservePitch,
                        );
                        if (choice == null || !hostContext.mounted) return;
                        final existing = ref
                            .read(offlineManagerProvider)
                            .entries[track.id];
                        if (existing != null &&
                            (existing.speed - choice.speed).abs() < 0.005 &&
                            existing.keepPitch == choice.keepPitch) {
                          showToast(
                            hostContext,
                            'Already downloaded at this speed',
                          );
                          return;
                        }
                        ref
                            .read(offlineManagerProvider.notifier)
                            .downloadTrack(
                              track,
                              speed: choice.speed,
                              keepPitch: choice.keepPitch,
                            );
                        final speed = (choice.speed - 1.0).abs() < 0.005
                            ? ''
                            : ' at ${_speedLabel(choice.speed)}';
                        showToast(hostContext, 'Downloading$speed for offline');
                      },
              ),
            item(LucideIcons.radio, 'Start radio', () {
              done('Starting radio…');
              player.startRadio([track], id: track.id);
            }),
            item(LucideIcons.user, 'Go to artist', () {
              done(null);
              openArtistOf(ref, track);
            }),
            if (albumIdOf(track) != null)
              item(LucideIcons.disc3, 'Go to album', () {
                done(null);
                if (hostContext.mounted) {
                  _openAlbumFrom(ref, albumIdOf(track)!);
                }
              }),
            item(LucideIcons.fileText, 'Show credits', () {
              done(null);
              if (hostContext.mounted) showCreditsSheet(hostContext, track);
            }),
            if (track.localFilePath != null)
              item(LucideIcons.pencil, 'Edit song details', () {
                done(null);
                if (hostContext.mounted) {
                  LocalMetadataDialog.show(hostContext, ref, track);
                }
              }),
            item(
              LucideIcons.share2,
              'Share',
              link == null
                  ? null
                  : () {
                      done(null);
                      _shareChannel.invokeMethod('text', {
                        'text': link,
                        'subject': '${track.title} – $artists',
                      }).ignore();
                    },
            ),
            item(
              LucideIcons.link,
              'Copy song link',
              link == null
                  ? null
                  : () {
                      Clipboard.setData(ClipboardData(text: link));
                      done('Link copied');
                    },
            ),
            item(
              LucideIcons.eyeOff,
              isHidden ? 'Show this song again' : 'Hide this song',
              () async {
                done(
                  isHidden
                      ? 'This song will show up again'
                      : 'Hidden. Bring it back from Library',
                );
                await libraryCtrl.toggleHideTrack(track);
                if (!isHidden &&
                    ref.read(audioPlayerProvider).currentTrack?.id == track.id)
                  await player.next();
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

/// Opens an album in the current tab, closing the now-playing screen first.
void _openAlbumFrom(WidgetRef ref, int albumId) {
  rootNavigatorKey.currentState?.popUntil((route) => route.isFirst);
  final tab = ref.read(shellTabProvider);
  tabNavigatorKeys[tab]?.currentState?.push(
    MaterialPageRoute(builder: (_) => AlbumPage(albumId: albumId)),
  );
}
