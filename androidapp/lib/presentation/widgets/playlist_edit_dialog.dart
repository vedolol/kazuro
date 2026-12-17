import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/presentation/ui.dart';
import 'package:ascent_core/core/utils/playlist_cover.dart';
import 'package:ascent_core/domain/models/playlist.dart';

/// Rename a playlist and change its description or cover.
Future<void> showPlaylistEditDialog(BuildContext context, Playlist playlist) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppConstants.surfaceRaised,
    builder: (_) => _PlaylistEditSheet(playlist: playlist),
  );
}

class _PlaylistEditSheet extends ConsumerStatefulWidget {
  final Playlist playlist;

  const _PlaylistEditSheet({required this.playlist});

  @override
  ConsumerState<_PlaylistEditSheet> createState() => _PlaylistEditSheetState();
}

class _PlaylistEditSheetState extends ConsumerState<_PlaylistEditSheet> {
  late final TextEditingController _name;
  late final TextEditingController _description;
  String? _cover;
  bool _coverChanged = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.playlist.name);
    _description = TextEditingController(text: widget.playlist.description);
    _cover = widget.playlist.customCoverUrl;
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _pickCover() async {
    final cover = await pickPlaylistCover();
    if (!mounted || cover == null) return;
    setState(() {
      _cover = cover;
      _coverChanged = true;
    });
  }

  void _removeCover() {
    setState(() {
      _cover = null;
      _coverChanged = true;
    });
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty || _saving) return;
    setState(() => _saving = true);
    await ref
        .read(libraryControllerProvider.notifier)
        .updatePlaylist(
          widget.playlist.id,
          name: name,
          description: _description.text,
          customCoverUrl: _cover,
          clearCustomCover: _coverChanged && _cover == null,
        );
    if (mounted) Navigator.of(context).pop();
  }

  InputDecoration _decoration(String hint) => InputDecoration(
    hintText: hint,
    filled: true,
    fillColor: Colors.white.withOpacity(0.06),
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide.none,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final preview = _cover ?? widget.playlist.displayCoverUrl;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: AppConstants.textTertiary.withOpacity(0.5),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Edit playlist',
                    style: TextStyle(
                      fontSize: AppFont.heading,
                      fontWeight: FontWeight.w700,
                      color: AppConstants.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(
                    LucideIcons.x,
                    size: 20,
                    color: AppConstants.textSecondary,
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Artwork(url: preview, size: 88, radius: 9),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Cover',
                        style: TextStyle(
                          fontSize: AppFont.body,
                          fontWeight: FontWeight.w600,
                          color: AppConstants.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: _pickCover,
                            icon: const Icon(LucideIcons.imagePlus, size: 17),
                            label: const Text('Choose image'),
                          ),
                          if (_cover != null)
                            TextButton(
                              onPressed: _removeCover,
                              child: const Text('Remove'),
                            ),
                        ],
                      ),
                      const Text(
                        'Cropped to a square and saved with the playlist.',
                        style: TextStyle(
                          fontSize: AppFont.small,
                          color: AppConstants.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 22),
            TextField(
              controller: _name,
              autofocus: true,
              textInputAction: TextInputAction.next,
              textCapitalization: TextCapitalization.sentences,
              decoration: _decoration('Playlist name'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _description,
              maxLines: 4,
              minLines: 2,
              textCapitalization: TextCapitalization.sentences,
              decoration: _decoration('What is this playlist about?'),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: _saving ? null : _save,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    child: Text(_saving ? 'Saving…' : 'Save'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
