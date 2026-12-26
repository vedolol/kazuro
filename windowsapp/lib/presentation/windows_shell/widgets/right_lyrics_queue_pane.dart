import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/appearance_controller.dart';
import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/core/theme/dynamic_theme_provider.dart';
import 'package:ascent_core/presentation/kazuro_ui.dart';
import 'package:ascent_core/presentation/ui.dart';
import 'package:ascent_core/presentation/artists_text.dart';
import 'package:ascent_core/domain/models/music_track.dart';

import 'track_context_menu.dart';
import 'word_synced_lyric_widget.dart';

class RightLyricsQueuePane extends ConsumerStatefulWidget {
  final VoidCallback? onClose;

  const RightLyricsQueuePane({super.key, this.onClose});

  @override
  ConsumerState<RightLyricsQueuePane> createState() =>
      _RightLyricsQueuePaneState();
}

class _RightLyricsQueuePaneState extends ConsumerState<RightLyricsQueuePane> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final legacy = ref.watch(
      appearanceSettingsProvider.select((a) => a.legacyUi),
    );
    final body = Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 6, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Expanded(
                          child: _TabLabel(
                            label: 'Lyrics',
                            selected: _tab == 0,
                            onTap: () => setState(() => _tab = 0),
                          ),
                        ),
                        Expanded(
                          child: _TabLabel(
                            label: 'Queue',
                            selected: _tab == 1,
                            onTap: () => setState(() => _tab = 1),
                          ),
                        ),
                        Expanded(
                          child: _TabLabel(
                            label: 'History',
                            selected: _tab == 2,
                            onTap: () => setState(() => _tab = 2),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.onClose != null)
                    IconAction(
                      icon: LucideIcons.x,
                      size: 16,
                      tooltip: 'Close',
                      onPressed: widget.onClose,
                    ),
                ],
              ),
            ),
            Expanded(
              child: IndexedStack(
                index: _tab,
                children: const [
                  WordSyncedLyricWidget(fontSize: AppFont.heading),
                  _QueueList(),
                  _HistoryList(),
                ],
              ),
            ),
          ],
        );

    return SizedBox(
      width: AppConstants.sidePaneWidth,
      child: legacy
          ? AppearanceSurface(
              color: AppConstants.surface,
              opacityScale: 0.9,
              blurEnabled: false,
              child: body,
            )
          : Container(
              decoration: floatingDecoration(),
              clipBehavior: Clip.antiAlias,
              child: body,
            ),
    );
  }
}

class _TabLabel extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _TabLabel({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          margin: const EdgeInsets.only(right: 2),
          decoration: BoxDecoration(
            color: selected ? AppConstants.textPrimary : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: AppFont.small,
              fontWeight: FontWeight.w600,
              color: selected
                  ? AppConstants.background
                  : AppConstants.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _QueueList extends ConsumerWidget {
  const _QueueList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(audioPlayerProvider);
    final accent = ref.watch(dynamicThemeProvider.select((t) => t.accentColor));
    final controller = ref.read(audioPlayerProvider.notifier);

    if (player.queue.isEmpty) {
      return const EmptyState(
        icon: LucideIcons.listMusic,
        title: 'Your queue is empty',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 8, 6),
          child: Row(
            children: [
              Text(
                '${player.queue.length} ${player.queue.length == 1 ? 'song' : 'songs'}',
                style: const TextStyle(
                  fontSize: AppFont.small,
                  color: AppConstants.textTertiary,
                ),
              ),
              const Spacer(),
              IconAction(
                icon: LucideIcons.listPlus,
                size: 15,
                tooltip: 'Save queue as playlist',
                onPressed: () async {
                  if (player.queue.isEmpty) return;
                  final now = DateTime.now();
                  final name = 'Queue · ${now.day}/${now.month}';
                  final playlist = await ref
                      .read(libraryControllerProvider.notifier)
                      .addPlaylist(name, player.queue);
                  if (context.mounted)
                    showToast(context, 'Saved as ${playlist.name}');
                },
              ),
              if (player.currentIndex >= 0 &&
                  player.currentIndex < player.queue.length - 1)
                IconAction(
                  icon: LucideIcons.listX,
                  size: 15,
                  tooltip: 'Clear upcoming',
                  onPressed: () {
                    controller.clearUpcoming();
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(
                          content: const Text('Cleared upcoming songs'),
                          action: SnackBarAction(
                            label: 'Undo',
                            onPressed: controller.undoQueueChange,
                          ),
                        ),
                      );
                  },
                ),
              if (player.queue.length > 1)
                IconAction(
                  icon: LucideIcons.trash2,
                  size: 15,
                  tooltip: 'Clear queue',
                  onPressed: () {
                    controller.clearQueue();
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(
                          content: const Text('Cleared the queue'),
                          action: SnackBarAction(
                            label: 'Undo',
                            onPressed: controller.undoQueueChange,
                          ),
                        ),
                      );
                  },
                ),
            ],
          ),
        ),
        Expanded(
          child: ReorderableListView.builder(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
            buildDefaultDragHandles: false,
            itemCount: player.queue.length,
            onReorder: (oldIdx, newIdx) {
              if (newIdx > oldIdx) newIdx -= 1;
              controller.reorderQueue(oldIdx, newIdx);
            },
            itemBuilder: (context, index) {
              final item = player.queue[index];
              final isCurrent = index == player.currentIndex;
              return ReorderableDragStartListener(
                key: ValueKey('queue_${item.id}_$index'),
                index: index,
                child: _QueueRow(
                  title: item.title,
                  track: item,
                  artUrl: item.artUrl,
                  isCurrent: isCurrent,
                  accent: accent,
                  onTap: () => controller.playTrack(item),
                  onRemove: () {
                    controller.removeFromQueue(index);
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(
                          content: const Text('Removed from queue'),
                          action: SnackBarAction(
                            label: 'Undo',
                            onPressed: controller.undoQueueChange,
                          ),
                        ),
                      );
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _HistoryList extends ConsumerWidget {
  const _HistoryList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(audioPlayerProvider);
    final controller = ref.read(audioPlayerProvider.notifier);
    if (player.history.isEmpty) {
      return const EmptyState(
        icon: LucideIcons.history,
        title: 'Nothing played yet',
        message: 'Songs you play will show up here.',
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 12),
      itemCount: player.history.length,
      itemBuilder: (context, index) {
        final item = player.history[index];
        return ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          leading: Artwork(url: item.artUrl, size: 38, radius: 4),
          title: Text(
            item.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: AppFont.body,
              color: AppConstants.textPrimary,
            ),
          ),
          subtitle: ArtistsText(
            item,
            style: const TextStyle(
              fontSize: AppFont.small,
              color: AppConstants.textSecondary,
            ),
          ),
          onTap: () => controller.playTrack(item),
        );
      },
    );
  }
}

class _QueueRow extends StatefulWidget {
  final String title;
  final MusicTrack track;
  final String? artUrl;
  final bool isCurrent;
  final Color accent;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  const _QueueRow({
    required this.title,
    required this.track,
    required this.artUrl,
    required this.isCurrent,
    required this.accent,
    required this.onTap,
    required this.onRemove,
  });

  @override
  State<_QueueRow> createState() => _QueueRowState();
}

class _QueueRowState extends State<_QueueRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onHover: (hovered) => setState(() => _hovered = hovered),
      onPressed: widget.onTap,
      builder: (context, _) => Container(
        height: 54,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: _hovered ? AppConstants.hover : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          children: [
            Artwork(url: widget.artUrl, size: 38, radius: 4),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppFont.body,
                      fontWeight: FontWeight.w500,
                      color: widget.isCurrent
                          ? widget.accent
                          : AppConstants.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  ArtistsText(
                    widget.track,
                    style: const TextStyle(
                      fontSize: AppFont.small,
                      color: AppConstants.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            if (_hovered && !widget.isCurrent)
              IconAction(
                icon: LucideIcons.x,
                size: 15,
                tooltip: 'Remove',
                onPressed: widget.onRemove,
              ),
          ],
        ),
      ),
    );
  }
}
