import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/application/sync_controller.dart';
import 'package:ascent_core/presentation/ui.dart';

import 'import_playlist_dialog.dart';
import 'playlist_actions.dart';
import 'settings_dialog.dart';

class LeftNavSidebar extends ConsumerWidget {
  const LeftNavSidebar({super.key});

  Future<void> _showCreatePlaylistDialog(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _NewPlaylistDialog(),
    );
    if (name != null && name.trim().isNotEmpty) {
      ref.read(libraryControllerProvider.notifier).createPlaylist(name);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(libraryControllerProvider);
    final nav = ref.read(libraryControllerProvider.notifier);

    final sync = ref.watch(syncControllerProvider);
    final scale = context.uiScale;

    return AppearanceSurface(
      color: AppConstants.surface,
      opacityScale: 0.75,
      radiusScale: 0,
      blurEnabled: false,
      child: SizedBox(
        width: AppConstants.sidebarWidth,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  10 * scale,
                  6 * scale,
                  10 * scale,
                  16 * scale,
                ),
                children: [
                  _NavItem(
                    icon: LucideIcons.house,
                    label: 'Home',
                    isActive: library.activeView == ActiveView.home,
                    onTap: () => nav.navigateTo(ActiveView.home),
                  ),
                  _NavItem(
                    icon: LucideIcons.search,
                    label: 'Search',
                    isActive: library.activeView == ActiveView.search,
                    onTap: () => nav.navigateTo(ActiveView.search),
                  ),
                  _NavItem(
                    icon: LucideIcons.sparkles,
                    label: 'Taste Lab',
                    isActive: library.activeView == ActiveView.tasteLab,
                    onTap: () => nav.navigateTo(ActiveView.tasteLab),
                  ),
                  const SizedBox(height: 20),
                  const _SectionLabel('Library'),
                  _NavItem(
                    icon: LucideIcons.heart,
                    label: 'Liked songs',
                    isActive: library.activeView == ActiveView.liked,
                    onTap: () => nav.navigateTo(ActiveView.liked),
                  ),
                  _NavItem(
                    icon: LucideIcons.users,
                    label: 'Following',
                    isActive: library.activeView == ActiveView.following,
                    onTap: () => nav.navigateTo(ActiveView.following),
                  ),
                  _NavItem(
                    icon: LucideIcons.download,
                    label: 'Downloads',
                    isActive: library.activeView == ActiveView.downloads,
                    onTap: () => nav.navigateTo(ActiveView.downloads),
                  ),
                  _NavItem(
                    icon: LucideIcons.folder,
                    label: 'Local files',
                    isActive: library.activeView == ActiveView.localFolders,
                    onTap: () => nav.navigateTo(ActiveView.localFolders),
                  ),
                  if (library.hiddenTracks.isNotEmpty)
                    _NavItem(
                      icon: LucideIcons.eyeOff,
                      label: 'Hidden songs',
                      isActive: library.activeView == ActiveView.hidden,
                      onTap: () => nav.navigateTo(ActiveView.hidden),
                    ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      const Expanded(child: _SectionLabel('Playlists')),
                      IconAction(
                        icon: LucideIcons.import,
                        size: 15,
                        tooltip: 'Import from Spotify or YouTube',
                        onPressed: () => ImportPlaylistDialog.show(context),
                      ),
                      IconAction(
                        icon: LucideIcons.plus,
                        size: 15,
                        tooltip: 'New playlist',
                        onPressed: () =>
                            _showCreatePlaylistDialog(context, ref),
                      ),
                    ],
                  ),
                  if (library.playlists.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: Text(
                        'No playlists yet',
                        style: TextStyle(
                          fontSize: AppFont.caption,
                          color: AppConstants.textTertiary,
                        ),
                      ),
                    )
                  else
                    ...library.sortedPlaylists.map((playlist) {
                      return _NavItem(
                        icon: LucideIcons.listMusic,
                        artworkUrl: playlist.displayCoverUrl,
                        label: playlist.name,
                        isActive:
                            library.activeView == ActiveView.playlistDetail &&
                            library.selectedPlaylistId == playlist.id,
                        onTap: () => nav.navigateTo(
                          ActiveView.playlistDetail,
                          playlistId: playlist.id,
                        ),
                        onContextMenu: (position) => showPlaylistContextMenu(
                          context: context,
                          ref: ref,
                          playlist: playlist,
                          position: position,
                        ),
                      );
                    }),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                10 * scale,
                0,
                10 * scale,
                10 * scale,
              ),
              child: _NavItem(
                icon: LucideIcons.settings,
                label: switch (sync.status) {
                  SyncStatus.connected => 'Settings · synced',
                  SyncStatus.offline => 'Settings · sync offline',
                  _ => 'Settings',
                },
                isActive: false,
                onTap: () => SettingsDialog.show(context),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;

  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    final scale = context.uiScale;
    return Padding(
      padding: EdgeInsets.fromLTRB(12 * scale, 0, 12 * scale, 6 * scale),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: AppFont.small,
          fontWeight: FontWeight.w600,
          color: AppConstants.textTertiary,
        ),
      ),
    );
  }
}

class _NavItem extends StatefulWidget {
  final IconData icon;
  final String? artworkUrl;
  final String label;
  final bool isActive;
  final VoidCallback onTap;
  final ValueChanged<Offset>? onContextMenu;

  const _NavItem({
    required this.icon,
    this.artworkUrl,
    required this.label,
    required this.isActive,
    required this.onTap,
    this.onContextMenu,
  });

  @override
  State<_NavItem> createState() => _NavItemState();
}

class _NavItemState extends State<_NavItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final fg = widget.isActive || _hovered
        ? AppConstants.textPrimary
        : AppConstants.textSecondary;
    final scale = context.uiScale;

    return Pressable(
      onHover: (hovered) => setState(() => _hovered = hovered),
      onPressed: widget.onTap,
      onSecondaryTap: widget.onContextMenu,
      label: widget.label,
      radius: BorderRadius.circular(6),
      builder: (context, _) => Container(
        height: 36 * scale,
        margin: EdgeInsets.only(bottom: 2 * scale),
        padding: EdgeInsets.symmetric(horizontal: 12 * scale),
        decoration: BoxDecoration(
          color: widget.isActive
              ? Colors.white.withOpacity(0.08)
              : (_hovered ? AppConstants.hover : Colors.transparent),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          children: [
            if (widget.artworkUrl != null)
              Artwork(url: widget.artworkUrl, size: 20 * scale, radius: 3)
            else
              Icon(widget.icon, size: 17 * scale, color: fg),
            SizedBox(width: 12 * scale),
            Expanded(
              child: Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppFont.body,
                  fontWeight: widget.isActive
                      ? FontWeight.w600
                      : FontWeight.w500,
                  color: fg,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NewPlaylistDialog extends StatefulWidget {
  const _NewPlaylistDialog();

  @override
  State<_NewPlaylistDialog> createState() => _NewPlaylistDialogState();
}

class _NewPlaylistDialogState extends State<_NewPlaylistDialog> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    void submit() => Navigator.of(context).pop(_ctrl.text);

    return AppearanceDialog(
      child: SizedBox(
        width: 360,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'New playlist',
                style: TextStyle(
                  fontSize: AppFont.title,
                  fontWeight: FontWeight.w600,
                  color: AppConstants.textPrimary,
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _ctrl,
                autofocus: true,
                style: const TextStyle(
                  fontSize: AppFont.body,
                  color: AppConstants.textPrimary,
                ),
                decoration: InputDecoration(
                  hintText: 'Name',
                  hintStyle: const TextStyle(color: AppConstants.textTertiary),
                  isDense: true,
                  filled: true,
                  fillColor: Colors.white.withOpacity(0.06),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                    borderSide: BorderSide.none,
                  ),
                ),
                onSubmitted: (_) => submit(),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  PillButton(
                    label: 'Cancel',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 8),
                  PillButton(label: 'Create', primary: true, onPressed: submit),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
