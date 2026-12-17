import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../application/audio_player_controller.dart';
import '../application/library_controller.dart';
import '../application/lyrics_search_controller.dart';
import '../core/constants/app_constants.dart';
import '../domain/models/music_track.dart';
import 'ui.dart';

const _writableExtensions = {'.mp3', '.flac', '.wav', '.m4a', '.mp4'};

/// Edits the tags of a local audio file: title, artist, album, year and cover.
class LocalMetadataDialog extends ConsumerStatefulWidget {
  final MusicTrack track;

  const LocalMetadataDialog({super.key, required this.track});

  static Future<MusicTrack?> show(
    BuildContext context,
    WidgetRef ref,
    MusicTrack track,
  ) {
    return showDialog<MusicTrack>(
      context: context,
      builder: (_) => LocalMetadataDialog(track: track),
    );
  }

  @override
  ConsumerState<LocalMetadataDialog> createState() =>
      _LocalMetadataDialogState();
}

class _LocalMetadataDialogState extends ConsumerState<LocalMetadataDialog> {
  late final TextEditingController _title = TextEditingController(
    text: widget.track.title,
  );
  late final TextEditingController _artist = TextEditingController(
    text: widget.track.artist,
  );
  late final TextEditingController _album = TextEditingController(
    text: widget.track.album,
  );
  late final TextEditingController _year = TextEditingController(
    text: widget.track.year?.toString() ?? '',
  );
  String? _coverPath;
  bool _busy = false;
  String? _error;

  bool get _supported {
    final path = widget.track.localFilePath;
    if (path == null) return false;
    return _writableExtensions.contains(p.extension(path).toLowerCase());
  }

  @override
  void dispose() {
    _title.dispose();
    _artist.dispose();
    _album.dispose();
    _year.dispose();
    super.dispose();
  }

  Future<void> _pickCover() async {
    try {
      final files = await FilePicker.pickFiles(type: FileType.image);
      if (files.isEmpty) return;
      final file = files.first;
      if (file.path != null) {
        setState(() => _coverPath = file.path);
        return;
      }
      final bytes = await file.readAsBytes();
      final dir = await getTemporaryDirectory();
      final target = File(
        p.join(dir.path, 'cover_${DateTime.now().millisecondsSinceEpoch}.jpg'),
      );
      await target.writeAsBytes(bytes, flush: true);
      if (mounted) setState(() => _coverPath = target.path);
    } catch (error) {
      if (mounted) setState(() => _error = 'Could not read that image.');
    }
  }

  Future<void> _save() async {
    if (!_supported || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final year = int.tryParse(_year.text.trim());
      final updated = await ref
          .read(libraryControllerProvider.notifier)
          .updateLocalMetadata(
            widget.track,
            title: _title.text,
            artist: _artist.text,
            album: _album.text,
            year: year,
            coverPath: _coverPath,
          );
      ref.read(audioPlayerProvider.notifier).replaceTrackMetadata(updated);
      ref.read(lyricsSearchProvider.notifier).refreshTrack(updated);
      if (mounted) Navigator.of(context).pop(updated);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Could not write the tags: $error';
        });
      }
    }
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    int maxLines = 1,
    TextInputType? keyboardType,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: AppFont.caption,
            color: AppConstants.textSecondary,
          ),
        ),
        const SizedBox(height: 5),
        TextField(
          controller: controller,
          maxLines: maxLines,
          keyboardType: keyboardType,
          style: const TextStyle(
            fontSize: AppFont.body,
            color: AppConstants.textPrimary,
          ),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: Colors.white.withOpacity(0.06),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: BorderSide.none,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final cover = _coverPath ?? widget.track.artUrl;
    final width = (MediaQuery.sizeOf(context).width - 60).clamp(300.0, 460.0);
    return AppearanceDialog(
      child: SizedBox(
        width: width,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 18, 18, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Edit song details',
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
                    tooltip: 'Close',
                    onPressed: _busy ? null : () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 104,
                    height: 104,
                    child: Artwork(url: cover, size: 104, radius: 8),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _pickCover,
                          icon: const Icon(LucideIcons.imagePlus, size: 16),
                          label: const Text('Choose cover'),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _supported
                              ? 'Writes the tags into the audio file and stores the cover next to it.'
                              : 'This file type is read-only. Tag writing works for MP3, FLAC, WAV, M4A and MP4.',
                          style: TextStyle(
                            fontSize: AppFont.small,
                            height: 1.35,
                            color: _supported
                                ? AppConstants.textTertiary
                                : AppConstants.warning,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _field('Title', _title),
              const SizedBox(height: 12),
              _field('Artist', _artist),
              const SizedBox(height: 12),
              _field('Album', _album),
              const SizedBox(height: 12),
              SizedBox(
                width: 120,
                child: _field(
                  'Year',
                  _year,
                  keyboardType: TextInputType.number,
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: const TextStyle(
                    fontSize: AppFont.caption,
                    color: AppConstants.danger,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: _busy ? null : () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _supported && !_busy ? _save : null,
                    child: _busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Save'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
