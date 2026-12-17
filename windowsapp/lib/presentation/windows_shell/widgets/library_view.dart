import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/discovery_controller.dart';
import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:ascent_core/domain/models/playlist.dart';
import 'package:ascent_core/presentation/kazuro_ui.dart';
import 'package:ascent_core/presentation/ui.dart';

import 'package:ascent_core/application/artist_controller.dart';

import 'collection_header.dart';
import 'import_playlist_dialog.dart';
import 'new_playlist_dialog.dart';
import 'playlist_actions.dart';

enum _Filter { all, playlists, artists, onThisPc }

/// The Library tab: Liked songs, playlists, followed artists and the music
/// on this PC, as cards.
class LibraryView extends ConsumerStatefulWidget {
  const LibraryView({super.key});

  @override
  ConsumerState<LibraryView> createState() => _LibraryViewState();
}

class _LibraryViewState extends ConsumerState<LibraryView> {
  _Filter _filter = _Filter.all;

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(libraryControllerProvider);
    final artists = ref.watch(followProvider);
    final nav = ref.read(libraryControllerProvider.notifier);
    final show = (_Filter f) => _filter == _Filter.all || _filter == f;

    return LayoutBuilder(
      builder: (context, box) {
        const pad = 32.0;
        const gap = 16.0;
        final width = box.maxWidth - pad * 2;
        final columns = (width / 200).floor().clamp(2, 8);
        final cell = (width - gap * (columns - 1)) / columns;

        return ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            PageHeader(
              title: 'Your library',
              subtitle:
                  '${library.playlists.length} playlists · '
                  '${songCount(library.likedTracks.length)} liked · '
                  '${artists.length} artists',
              trailing: Row(
                children: [
                  PillButton(
                    label: 'Import',
                    icon: LucideIcons.import,
                    onPressed: () => ImportPlaylistDialog.show(context),
                  ),
                  const SizedBox(width: 8),
                  PillButton(
                    label: 'New playlist',
                    icon: LucideIcons.plus,
                    primary: true,
                    onPressed: () => NewPlaylistDialog.show(context, ref),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(pad, 0, pad, 24),
              child: PillTabs<_Filter>(
                compact: true,
                tabs: const [
                  PillTab(_Filter.all, 'All'),
                  PillTab(_Filter.playlists, 'Playlists'),
                  PillTab(_Filter.artists, 'Artists'),
                  PillTab(_Filter.onThisPc, 'On this PC'),
                ],
                selected: _filter,
                onSelect: (f) => setState(() => _filter = f),
              ),
            ),
            if (show(_Filter.playlists))
              Padding(
                padding: const EdgeInsets.fromLTRB(pad, 0, pad, 16),
                child: _LikedBanner(
                  tracks: library.likedTracks,
                  onOpen: () => nav.navigateTo(ActiveView.liked),
                ),
              ),
            if (show(_Filter.onThisPc))
              Padding(
                padding: const EdgeInsets.fromLTRB(pad, 0, pad, 32),
                child: Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final tile in [
                      (
                        LucideIcons.download,
                        'Downloads',
                        'Saved for offline',
                        AppConstants.info,
                        ActiveView.downloads,
                      ),
                      (
                        LucideIcons.hardDrive,
                        'Local files',
                        songCount(library.localTracks.length),
                        AppConstants.success,
                        ActiveView.localFolders,
                      ),
                      (
                        LucideIcons.userCheck,
                        'Following',
                        '${artists.length} artists',
                        AppConstants.accentBlue,
                        ActiveView.following,
                      ),
                      if (library.hiddenTracks.isNotEmpty)
                        (
                          LucideIcons.eyeOff,
                          'Hidden songs',
                          songCount(library.hiddenTracks.length),
                          AppConstants.slate,
                          ActiveView.hidden,
                        ),
                    ])
                      SizedBox(
                        width: columns >= 4
                            ? (width - gap * 3) / 4
                            : (width - gap) / 2,
                        child: _ShortcutTile(
                          icon: tile.$1,
                          title: tile.$2,
                          subtitle: tile.$3,
                          color: tile.$4,
                          onTap: () => nav.navigateTo(tile.$5),
                        ),
                      ),
                  ],
                ),
              ),
            if (show(_Filter.playlists)) ...[
              const _SectionTitle('Playlists'),
              if (library.playlists.isEmpty)
                const Padding(
                  padding: EdgeInsets.fromLTRB(pad, 0, pad, 32),
                  child: Text(
                    'No playlists yet. Make one, or import one from Spotify '
                    'or YouTube.',
                    style: AppText.meta,
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.fromLTRB(pad, 0, pad, 32),
                  child: Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: [
                      for (final playlist in library.sortedPlaylists)
                        SizedBox(
                          width: cell,
                          child: _PlaylistCard(
                            playlist: playlist,
                            size: cell,
                            onOpen: () => nav.navigateTo(
                              ActiveView.playlistDetail,
                              playlistId: playlist.id,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
            if (show(_Filter.artists) && artists.isNotEmpty) ...[
              const _SectionTitle('Artists'),
              Padding(
                padding: const EdgeInsets.fromLTRB(pad, 0, pad, 32),
                child: Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (final artist in artists)
                      SizedBox(
                        width: cell,
                        child: Pressable(
                          label: artist.name,
                          radius: BorderRadius.circular(
                            AppConstants.radiusCard,
                          ),
                          onPressed: () => openArtist(ref, (
                            deezerId: artist.deezerId,
                            name: artist.name,
                          )),
                          builder: (context, hovered) => AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            padding: const EdgeInsets.all(12),
                            decoration:
                                glassDecoration(
                                  radius: AppConstants.radiusCard,
                                  color: hovered
                                      ? AppConstants.glassStrong
                                      : Colors.transparent,
                                ).copyWith(
                                  border: Border.all(
                                    color: hovered
                                        ? AppConstants.glassBorder
                                        : Colors.transparent,
                                  ),
                                ),
                            child: Column(
                              children: [
                                ClipOval(
                                  child: Artwork(
                                    url: artist.pictureUrl,
                                    size: cell - 24,
                                    radius: 0,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  artist.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: AppFont.body,
                                    fontWeight: FontWeight.w600,
                                    color: AppConstants.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                const Text('Artist', style: AppText.meta),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String text;

  const _SectionTitle(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(32, 0, 32, 14),
    child: Text(text, style: AppText.sectionTitle),
  );
}

/// The big Liked songs card at the top of the library.
class _LikedBanner extends StatelessWidget {
  final List<MusicTrack> tracks;
  final VoidCallback onOpen;

  const _LikedBanner({required this.tracks, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final covers = [
      for (final t in tracks)
        if (t.artUrl != null && t.artUrl!.isNotEmpty) t.artUrl,
    ].take(4).toList();
    return Pressable(
      label: 'Liked songs',
      radius: BorderRadius.circular(AppConstants.radiusPanel),
      onPressed: onOpen,
      builder: (context, hovered) => AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        height: 168,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppConstants.radiusPanel),
          border: Border.all(
            color: hovered
                ? AppConstants.glassHighlight
                : AppConstants.glassBorder,
          ),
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
        child: Stack(
          children: [
            // A fan of recent covers on the right
            for (var i = 0; i < covers.length; i++)
              Positioned(
                right: 28.0 + (covers.length - 1 - i) * 62,
                top: 24 + (i.isEven ? 0 : 10),
                child: Transform.rotate(
                  angle: (i - (covers.length - 1) / 2) * 0.07,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x66000000),
                          blurRadius: 18,
                          offset: Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Artwork(url: covers[i], size: 108, radius: 14),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.all(28),
              child: Row(
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.14),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppConstants.glassHighlight),
                    ),
                    child: const Icon(
                      LucideIcons.heart,
                      color: Colors.white,
                      size: 28,
                      fill: 1,
                    ),
                  ),
                  const SizedBox(width: 20),
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Liked songs',
                        style: TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -1,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        songCount(tracks.length),
                        style: TextStyle(
                          fontSize: AppFont.body,
                          color: Colors.white.withOpacity(0.75),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 20),
                  if (tracks.isNotEmpty)
                    CollectionPlayButton(
                      tracks: tracks,
                      source: 'liked',
                      accent: Colors.white,
                      size: 48,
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

class _ShortcutTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  const _ShortcutTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      label: title,
      radius: BorderRadius.circular(AppConstants.radiusCard + 2),
      onPressed: onTap,
      builder: (context, hovered) => AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        height: 76,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: glassDecoration(
          radius: AppConstants.radiusCard + 2,
          color: hovered ? AppConstants.glassStrong : AppConstants.glass,
          highlighted: hovered,
        ),
        child: Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                color: color.withOpacity(0.18),
              ),
              child: Icon(icon, size: 21, color: color),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppFont.body,
                      fontWeight: FontWeight.w700,
                      color: AppConstants.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.meta,
                  ),
                ],
              ),
            ),
            AnimatedOpacity(
              opacity: hovered ? 1 : 0.4,
              duration: const Duration(milliseconds: 160),
              child: const Icon(
                LucideIcons.chevronRight,
                size: 18,
                color: AppConstants.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlaylistCard extends ConsumerWidget {
  final Playlist playlist;
  final double size;
  final VoidCallback onOpen;

  const _PlaylistCard({
    required this.playlist,
    required this.size,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inner = size - 24;
    return GestureDetector(
      onSecondaryTapUp: (d) => showPlaylistContextMenu(
        context: context,
        ref: ref,
        playlist: playlist,
        position: d.globalPosition,
      ),
      child: Pressable(
        label: playlist.name,
        radius: BorderRadius.circular(AppConstants.radiusCard + 4),
        onPressed: onOpen,
        builder: (context, hovered) => AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.all(12),
          decoration: glassDecoration(
            radius: AppConstants.radiusCard + 4,
            color: hovered ? AppConstants.glassStrong : AppConstants.glass,
            highlighted: hovered,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  playlist.displayCoverUrl == null
                      ? IconCover(
                          icon: LucideIcons.listMusic,
                          color: AppConstants.accentBlue,
                          size: inner,
                          radius: 12,
                        )
                      : Artwork(
                          url: playlist.displayCoverUrl,
                          size: inner,
                          radius: 12,
                        ),
                  if (playlist.tracks.isNotEmpty)
                    Positioned(
                      right: 10,
                      bottom: 10,
                      child: AnimatedOpacity(
                        opacity: hovered ? 1 : 0,
                        duration: const Duration(milliseconds: 160),
                        child: CollectionPlayButton(
                          tracks: playlist.tracks,
                          source: 'playlist:${playlist.id}',
                          accent: AppConstants.textPrimary,
                          size: 42,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                playlist.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: AppFont.body,
                  fontWeight: FontWeight.w700,
                  color: AppConstants.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(songCount(playlist.tracks.length), style: AppText.meta),
            ],
          ),
        ),
      ),
    );
  }
}
