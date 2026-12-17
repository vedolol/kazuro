import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/discovery_controller.dart';

import 'following_page.dart';

import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_core/application/offline_manager.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/presentation/kazuro_ui.dart';
import 'package:ascent_core/presentation/ui.dart';
import 'package:ascent_core/application/sync_controller.dart';

import 'collection_page.dart';
import 'import_page.dart';
import 'sync_page.dart';
import 'taste_lab_page.dart';
import '../widgets/playback_settings_sheet.dart';
import '../widgets/playlist_actions.dart';
import '../shell_state.dart';

/// Asks for a playlist name; returns null if cancelled.
Future<String?> askPlaylistName(
  BuildContext context, {
  String title = 'New playlist',
  String initial = '',
}) {
  final ctrl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(
        title,
        style: const TextStyle(
          fontSize: AppFont.heading,
          fontWeight: FontWeight.w600,
        ),
      ),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(hintText: 'Name'),
        onSubmitted: (v) => Navigator.of(dialogContext).pop(v),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(ctrl.text),
          child: const Text('Save'),
        ),
      ],
    ),
  ).whenComplete(ctrl.dispose);
}

class LibraryPage extends ConsumerWidget {
  const LibraryPage({super.key});

  void _open(BuildContext context, CollectionKind kind, {String? playlistId}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CollectionPage(kind: kind, playlistId: playlistId),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryControllerProvider);
    final sync = ref.watch(syncControllerProvider);
    final offline = ref.watch(offlineManagerProvider);

    return ListView(
      padding: EdgeInsets.only(
        top: MediaQuery.paddingOf(context).top + 16,
        bottom: bottomInset(context),
      ),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 8, 12),
          child: Row(
            children: [
              const Expanded(child: Text('Library', style: AppText.pageTitle)),
              IconButton(
                icon: const Icon(
                  LucideIcons.settings2,
                  color: AppConstants.textPrimary,
                ),
                tooltip: 'Settings',
                onPressed: () => showPlaybackSettings(context),
              ),
              IconButton(
                icon: Icon(
                  LucideIcons.refreshCw,
                  color: switch (sync.status) {
                    SyncStatus.connected => AppConstants.success,
                    SyncStatus.offline => AppConstants.warning,
                    _ => AppConstants.textPrimary,
                  },
                ),
                tooltip: 'Sync with your PC',
                onPressed: () => Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => const SyncPage())),
              ),
              IconButton(
                icon: const Icon(
                  LucideIcons.import,
                  color: AppConstants.textPrimary,
                ),
                tooltip: 'Import from Spotify or YouTube',
                onPressed: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute(builder: (_) => const ImportPage())),
              ),
              IconButton(
                icon: const Icon(
                  LucideIcons.plus,
                  color: AppConstants.textPrimary,
                ),
                tooltip: 'New playlist',
                onPressed: () async {
                  final name = await askPlaylistName(context);
                  if (name != null && name.trim().isNotEmpty) {
                    ref
                        .read(libraryControllerProvider.notifier)
                        .createPlaylist(name);
                  }
                },
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: _LikedBanner(
            count: library.likedTracks.length,
            onTap: () => _open(context, CollectionKind.liked),
          ),
        ),
        _LibraryTile(
          leading: const IconCover(
            icon: LucideIcons.sparkles,
            color: AppConstants.violet,
            size: 56,
          ),
          title: 'Taste Lab',
          subtitle: 'Shape a mix from the artists already in your orbit',
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const TasteLabPage())),
        ),
        _LibraryTile(
          leading: const IconCover(
            icon: LucideIcons.users,
            color: AppConstants.violet,
            size: 56,
          ),
          title: 'Following',
          subtitle: ref.watch(followProvider).isEmpty
              ? 'Artists you follow'
              : '${ref.watch(followProvider).length} artists',
          onTap: () => Navigator.of(context)
              .push(MaterialPageRoute(builder: (_) => const FollowingPage())),
        ),
        _LibraryTile(
          leading: const IconCover(
            icon: LucideIcons.folder,
            color: AppConstants.info,
            size: 56,
          ),
          title: 'Local files',
          subtitle: library.localTracks.isEmpty
              ? 'Add music from your phone'
              : _count(library.localTracks.length),
          onTap: () => _open(context, CollectionKind.local),
        ),
        _LibraryTile(
          leading: const IconCover(
            icon: LucideIcons.download,
            color: AppConstants.success,
            size: 56,
          ),
          title: 'Offline',
          subtitle: offline.entries.isEmpty
              ? 'Download music to play without internet'
              : '${_count(offline.entries.length)} · ${_formatBytes(offline.totalBytes)}',
          onTap: () => _open(context, CollectionKind.offline),
        ),
        if (library.hiddenTracks.isNotEmpty)
          _LibraryTile(
            leading: const IconCover(
              icon: LucideIcons.eyeOff,
              color: AppConstants.slate,
              size: 56,
            ),
            title: 'Hidden songs',
            subtitle: _count(library.hiddenTracks.length),
            onTap: () => _open(context, CollectionKind.hidden),
          ),
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 22, 20, 10),
          child: Text('Playlists', style: AppText.sectionTitle),
        ),
        if (library.playlists.isEmpty)
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 4, 20, 0),
            child: Text(
              'No playlists yet. Tap + to make one.',
              style: TextStyle(
                fontSize: AppFont.body,
                color: AppConstants.textTertiary,
              ),
            ),
          )
        else
          for (final playlist in library.sortedPlaylists)
            _LibraryTile(
              leading: playlist.displayCoverUrl == null
                  ? const IconCover(
                      icon: LucideIcons.listMusic,
                      color: AppConstants.slate,
                      size: 56,
                    )
                  : Artwork(
                      url: playlist.displayCoverUrl,
                      size: 56,
                      radius: 10,
                    ),
              title: playlist.name,
              subtitle: playlist.description.trim().isEmpty
                  ? _count(playlist.tracks.length)
                  : '${_count(playlist.tracks.length)} · ${playlist.description.trim()}',
              onTap: () => _open(
                context,
                CollectionKind.playlist,
                playlistId: playlist.id,
              ),
              onMore: () => showPlaylistActions(
                context: context,
                ref: ref,
                playlist: playlist,
              ),
            ),
      ],
    );
  }

  static String _count(int n) => '$n ${n == 1 ? 'song' : 'songs'}';

  static String _formatBytes(int bytes) {
    if (bytes >= 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
    }
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(0)} MB';
    }
    return '${(bytes / 1024).toStringAsFixed(0)} KB';
  }
}

class _LibraryTile extends StatelessWidget {
  final Widget leading;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final VoidCallback? onMore;

  const _LibraryTile({
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          onLongPress: onMore,
          borderRadius: BorderRadius.circular(AppConstants.radiusCard + 2),
          child: Ink(
            padding: const EdgeInsets.fromLTRB(10, 10, 6, 10),
            decoration: glassDecoration(radius: AppConstants.radiusCard + 2),
            child: Row(
              children: [
                leading,
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: AppFont.title,
                          fontWeight: FontWeight.w500,
                          color: AppConstants.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: AppFont.caption,
                          color: AppConstants.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (onMore != null)
                  IconButton(
                    icon: const Icon(
                      LucideIcons.ellipsisVertical,
                      size: 20,
                      color: AppConstants.textTertiary,
                    ),
                    tooltip: 'Playlist options',
                    onPressed: onMore,
                  )
                else
                  const Icon(
                    LucideIcons.chevronRight,
                    size: 18,
                    color: AppConstants.textTertiary,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The big gradient Liked songs card at the top of the library.
class _LikedBanner extends StatelessWidget {
  final int count;
  final VoidCallback onTap;

  const _LikedBanner({required this.count, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppConstants.radiusPanel),
        child: Ink(
          height: 104,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppConstants.radiusPanel),
            border: Border.all(color: AppConstants.glassBorder),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                AppConstants.accentBlue,
                AppConstants.accentDeep,
                AppConstants.accentNavy,
              ],
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.14),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppConstants.glassHighlight),
                ),
                child: const Icon(
                  LucideIcons.heart,
                  color: Colors.white,
                  size: 26,
                  fill: 1,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Liked songs',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.8,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      LibraryPage._count(count),
                      style: TextStyle(
                        fontSize: AppFont.caption,
                        color: Colors.white.withOpacity(0.75),
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(LucideIcons.chevronRight, color: Colors.white),
            ],
          ),
        ),
      ),
    );
  }
}
