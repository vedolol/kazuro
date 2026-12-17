import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/presentation/ui.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:ascent_core/application/artist_credits.dart';

class AddToPlaylistDialog extends ConsumerStatefulWidget {
  final MusicTrack track;

  const AddToPlaylistDialog({super.key, required this.track});

  static Future<void> show(BuildContext context, MusicTrack track) {
    return showDialog(
      context: context,
      builder: (ctx) => AddToPlaylistDialog(track: track),
    );
  }

  @override
  ConsumerState<AddToPlaylistDialog> createState() =>
      _AddToPlaylistDialogState();
}

class _AddToPlaylistDialogState extends ConsumerState<AddToPlaylistDialog> {
  final TextEditingController _newPlaylistCtrl = TextEditingController();

  @override
  void dispose() {
    _newPlaylistCtrl.dispose();
    super.dispose();
  }

  Future<void> _createAndAdd() async {
    final name = _newPlaylistCtrl.text.trim();
    if (name.isEmpty) return;
    final library = ref.read(libraryControllerProvider.notifier);
    final playlist = await library.createPlaylist(name);
    await library.addTrackToPlaylist(playlist.id, widget.track);
    _newPlaylistCtrl.clear();
  }

  @override
  Widget build(BuildContext context) {
    final playlists = ref.watch(
      libraryControllerProvider.select((s) => s.playlists),
    );
    final artists = watchArtistNames(ref, widget.track);

    return Dialog(
      backgroundColor: AppConstants.surfaceRaised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: AppConstants.border),
      ),
      child: SizedBox(
        width: 380,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 12, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Add to playlist',
                      style: TextStyle(
                        fontSize: AppFont.title,
                        fontWeight: FontWeight.w600,
                        color: AppConstants.textPrimary,
                      ),
                    ),
                  ),
                  IconAction(
                    icon: LucideIcons.x,
                    size: 16,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  '${widget.track.title} · $artists',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: AppFont.caption,
                    color: AppConstants.textSecondary,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: TextField(
                  controller: _newPlaylistCtrl,
                  style: const TextStyle(
                    fontSize: AppFont.body,
                    color: AppConstants.textPrimary,
                  ),
                  decoration: InputDecoration(
                    hintText: 'New playlist name',
                    hintStyle: const TextStyle(
                      color: AppConstants.textTertiary,
                    ),
                    prefixIcon: const Icon(
                      LucideIcons.plus,
                      size: 16,
                      color: AppConstants.textTertiary,
                    ),
                    isDense: true,
                    filled: true,
                    fillColor: Colors.white.withOpacity(0.06),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide.none,
                    ),
                  ),
                  onSubmitted: (_) => _createAndAdd(),
                ),
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 260),
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: playlists.length,
                  itemBuilder: (context, index) {
                    final pl = playlists[index];
                    final contains = pl.tracks.any(
                      (t) => t.id == widget.track.id,
                    );
                    return ListTile(
                      dense: true,
                      contentPadding: const EdgeInsets.only(left: 4, right: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                      title: Text(
                        pl.name,
                        style: const TextStyle(
                          fontSize: AppFont.body,
                          color: AppConstants.textPrimary,
                        ),
                      ),
                      subtitle: Text(
                        '${pl.tracks.length} ${pl.tracks.length == 1 ? 'song' : 'songs'}',
                        style: const TextStyle(
                          fontSize: AppFont.small,
                          color: AppConstants.textTertiary,
                        ),
                      ),
                      trailing: Icon(
                        contains ? LucideIcons.circleCheck : LucideIcons.circle,
                        size: 18,
                        color: contains
                            ? AppConstants.textPrimary
                            : AppConstants.textTertiary,
                      ),
                      onTap: () {
                        final library = ref.read(
                          libraryControllerProvider.notifier,
                        );
                        if (contains) {
                          library.removeTrackFromPlaylist(
                            pl.id,
                            widget.track.id,
                          );
                        } else {
                          library.addTrackToPlaylist(pl.id, widget.track);
                        }
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
