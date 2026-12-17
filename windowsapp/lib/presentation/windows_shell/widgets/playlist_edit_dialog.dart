import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/presentation/ui.dart';
import 'package:ascent_core/core/utils/playlist_cover.dart';
import 'package:ascent_core/domain/models/playlist.dart';

/// Rename a playlist and change its description or cover.
class PlaylistEditDialog extends ConsumerStatefulWidget {
  final Playlist playlist;

  const PlaylistEditDialog({super.key, required this.playlist});

  static Future<void> show(BuildContext context, Playlist playlist) {
    return showDialog<void>(
      context: context,
      builder: (_) => PlaylistEditDialog(playlist: playlist),
    );
  }

  @override
  ConsumerState<PlaylistEditDialog> createState() => _PlaylistEditDialogState();
}

class _PlaylistEditDialogState extends ConsumerState<PlaylistEditDialog> {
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
    hintStyle: const TextStyle(color: AppConstants.textTertiary),
    filled: true,
    fillColor: Colors.white.withOpacity(0.06),
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: BorderSide.none,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final preview = _cover ?? widget.playlist.displayCoverUrl;
    return AppearanceDialog(
      child: SizedBox(
        width: 440,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Edit playlist',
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
                const SizedBox(height: 18),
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
                              fontSize: AppFont.caption,
                              fontWeight: FontWeight.w600,
                              color: AppConstants.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              PillButton(
                                label: 'Choose image',
                                icon: LucideIcons.imagePlus,
                                onPressed: _pickCover,
                              ),
                              if (_cover != null) ...[
                                const SizedBox(width: 8),
                                PillButton(
                                  label: 'Remove',
                                  onPressed: _removeCover,
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 6),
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
                const SizedBox(height: 20),
                const Text(
                  'Name',
                  style: TextStyle(
                    fontSize: AppFont.caption,
                    fontWeight: FontWeight.w600,
                    color: AppConstants.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _name,
                  autofocus: true,
                  textInputAction: TextInputAction.next,
                  style: const TextStyle(
                    fontSize: AppFont.body,
                    color: AppConstants.textPrimary,
                  ),
                  decoration: _decoration('Playlist name'),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Description',
                  style: TextStyle(
                    fontSize: AppFont.caption,
                    fontWeight: FontWeight.w600,
                    color: AppConstants.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _description,
                  maxLines: 4,
                  minLines: 2,
                  textCapitalization: TextCapitalization.sentences,
                  style: const TextStyle(
                    fontSize: AppFont.body,
                    color: AppConstants.textPrimary,
                  ),
                  decoration: _decoration('What is this playlist about?'),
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
                    PillButton(
                      label: _saving ? 'Saving…' : 'Save',
                      primary: true,
                      onPressed: _saving ? () {} : _save,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
