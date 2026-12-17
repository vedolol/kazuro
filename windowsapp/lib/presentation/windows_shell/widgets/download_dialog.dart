import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path/path.dart' as p;

import '../../../application/download_controller.dart';

import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/presentation/ui.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:ascent_core/application/artist_credits.dart';

import 'track_context_menu.dart';

/// Asks where to save [track] and in which format, then starts the download.
class DownloadDialog extends ConsumerStatefulWidget {
  final MusicTrack track;
  final DownloadFormat? format;

  const DownloadDialog({super.key, required this.track, this.format});

  /// [format] preselects a format (e.g. "Download as MP3"); otherwise the
  /// last one used is selected.
  static Future<void> show(
    BuildContext context,
    MusicTrack track, {
    DownloadFormat? format,
  }) {
    return showDialog(
      context: context,
      builder: (_) => DownloadDialog(track: track, format: format),
    );
  }

  @override
  ConsumerState<DownloadDialog> createState() => _DownloadDialogState();
}

class _DownloadDialogState extends ConsumerState<DownloadDialog> {
  late DownloadFormat _format;
  late double _speed;
  late bool _keepPitch;
  String? _folder;
  bool _hasConverter = true;

  @override
  void initState() {
    super.initState();
    final downloads = ref.read(downloadControllerProvider);
    _format = widget.format ?? downloads.format;
    _speed = downloads.speed;
    _keepPitch = downloads.keepPitch;
    if ((_speed - 1.0).abs() >= 0.005 && _format == DownloadFormat.original) {
      _format = DownloadFormat.mp3;
    }
    _folder = downloads.folder ?? DownloadController.defaultFolder();
    ref.read(downloadControllerProvider.notifier).hasConverter().then((has) {
      if (mounted) setState(() => _hasConverter = has);
    });
  }

  Future<void> _pickFolder() async {
    // Windows' folder dialog fails to open in a folder that doesn't exist
    // (the default one is only created by the first download), so start in
    // the nearest one that does
    String? start = _folder;
    while (start != null && !Directory(start).existsSync()) {
      final parent = p.dirname(start);
      start = parent == start ? null : parent;
    }
    String? picked;
    try {
      picked = await FilePicker.getDirectoryPath(
        dialogTitle: 'Choose where to save songs',
        initialDirectory: start,
      );
    } catch (e) {
      debugPrint('[DownloadDialog] Folder picker failed: $e');
      try {
        picked = await FilePicker.getDirectoryPath(
          dialogTitle: 'Choose where to save songs',
        );
      } catch (_) {
        if (mounted) showToast(context, "Couldn't open the folder picker");
      }
    }
    if (picked != null && mounted) setState(() => _folder = picked);
  }

  void _setSpeed(double value) {
    final clamped = value.clamp(0.5, 2.0);
    setState(() {
      _speed = clamped;
      if ((clamped - 1.0).abs() >= 0.005 &&
          _format == DownloadFormat.original) {
        _format = DownloadFormat.mp3;
      }
    });
  }

  String _speedLabel(double value) => value == value.roundToDouble()
      ? '${value.toInt()}×'
      : '${value.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '')}×';

  void _start() {
    final folder = _folder;
    if (folder == null) return;
    ref
        .read(downloadControllerProvider.notifier)
        .download(
          widget.track,
          format: _format,
          folder: folder,
          speed: _speed,
          keepPitch: _keepPitch,
        );
    final speed = (_speed - 1.0).abs() < 0.005
        ? ''
        : ' at ${_speedLabel(_speed)}';
    showToast(context, 'Downloading ${widget.track.title}$speed…');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final artists = watchArtistNames(ref, widget.track);
    return AppearanceDialog(
      child: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Download song',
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
                const SizedBox(height: 18),
                const _Label('Format'),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: _FormatOption(
                          title: 'MP3',
                          subtitle: 'Plays everywhere',
                          selected: _format == DownloadFormat.mp3,
                          onTap: () =>
                              setState(() => _format = DownloadFormat.mp3),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _FormatOption(
                          title: 'Original',
                          subtitle: 'Opus / M4A, no re-encoding',
                          selected: _format == DownloadFormat.original,
                          enabled: (_speed - 1.0).abs() < 0.005,
                          onTap: () =>
                              setState(() => _format = DownloadFormat.original),
                        ),
                      ),
                    ],
                  ),
                ),
                if (_format == DownloadFormat.mp3 && !_hasConverter)
                  const Padding(
                    padding: EdgeInsets.only(top: 8, right: 8),
                    child: Text(
                      'The first MP3 download also fetches the converter '
                      '(ffmpeg, about 75 MB, once).',
                      style: TextStyle(
                        fontSize: AppFont.small,
                        color: AppConstants.textTertiary,
                      ),
                    ),
                  ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    const _Label('Speed'),
                    const Spacer(),
                    Text(
                      _speedLabel(_speed),
                      style: const TextStyle(
                        fontSize: AppFont.caption,
                        fontWeight: FontWeight.w600,
                        color: AppConstants.textPrimary,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                ),
                Slider(
                  min: 0.5,
                  max: 2.0,
                  divisions: 30,
                  value: _speed,
                  label: _speedLabel(_speed),
                  onChanged: _setSpeed,
                ),
                const Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '0.5×',
                        style: TextStyle(
                          fontSize: AppFont.micro,
                          color: AppConstants.textTertiary,
                        ),
                      ),
                      Text(
                        '2×',
                        style: TextStyle(
                          fontSize: AppFont.micro,
                          color: AppConstants.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
                if ((_speed - 1.0).abs() >= 0.005)
                  const Padding(
                    padding: EdgeInsets.only(top: 4, right: 8),
                    child: Text(
                      'Speed-adjusted copies are saved as MP3. The original '
                      'playback speed is not changed.',
                      style: TextStyle(
                        fontSize: AppFont.small,
                        color: AppConstants.textTertiary,
                      ),
                    ),
                  ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Keep pitch',
                    style: TextStyle(
                      fontSize: AppFont.body,
                      color: AppConstants.textPrimary,
                    ),
                  ),
                  subtitle: const Text(
                    'Off makes a slowed copy deeper instead of robotic.',
                    style: TextStyle(
                      fontSize: AppFont.small,
                      color: AppConstants.textTertiary,
                    ),
                  ),
                  value: _keepPitch,
                  onChanged: (value) => setState(() => _keepPitch = value),
                ),
                const SizedBox(height: 10),
                const _Label('Save to'),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Container(
                          height: 38,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          alignment: Alignment.centerLeft,
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.04),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: AppConstants.border),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                LucideIcons.folder,
                                size: 15,
                                color: AppConstants.textTertiary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _folder ?? 'Choose a folder',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: AppFont.caption,
                                    color: AppConstants.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      PillButton(label: 'Change…', onPressed: _pickFolder),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      PillButton(
                        label: 'Cancel',
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      const SizedBox(width: 8),
                      PillButton(
                        label: 'Download',
                        icon: LucideIcons.download,
                        primary: true,
                        onPressed: _start,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: AppFont.small,
        fontWeight: FontWeight.w600,
        color: AppConstants.textTertiary,
      ),
    );
  }
}

class _FormatOption extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  const _FormatOption({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final content = AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: selected
            ? Colors.white.withOpacity(0.10)
            : Colors.white.withOpacity(enabled ? 0.03 : 0.015),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: selected ? AppConstants.textSecondary : AppConstants.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: AppFont.body,
              fontWeight: FontWeight.w600,
              color: enabled
                  ? AppConstants.textPrimary
                  : AppConstants.textTertiary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: AppFont.small,
              color: enabled
                  ? AppConstants.textTertiary
                  : AppConstants.textTertiary.withOpacity(0.5),
            ),
          ),
        ],
      ),
    );
    if (!enabled) return content;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(onTap: onTap, child: content),
    );
  }
}

/// Shows a message when a download finishes or fails, with a button to
/// open the folder. Place once, above the content.
class DownloadNotifier extends ConsumerWidget {
  final Widget child;

  const DownloadNotifier({super.key, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(downloadControllerProvider, (previous, next) {
      for (final entry in next.jobs.entries) {
        final before = previous?.jobs[entry.key]?.stage;
        final job = entry.value;
        // (no "before": loaded from history, not just finished)
        if (before == null || before == job.stage) continue;
        final messenger = ScaffoldMessenger.maybeOf(context);
        if (messenger == null) return;
        if (job.stage == DownloadStage.done) {
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(
              _snack(
                'Saved ${job.track.title}',
                action: SnackBarAction(
                  label: 'Show in folder',
                  textColor: AppConstants.textPrimary,
                  onPressed: () => DownloadController.showInFolder(job.path!),
                ),
              ),
            );
        } else if (job.stage == DownloadStage.failed) {
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(_snack('${job.track.title}: ${job.error}'));
        }
      }
    });
    return child;
  }

  static SnackBar _snack(String message, {SnackBarAction? action}) {
    return SnackBar(
      content: Text(
        message,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: AppFont.caption,
          color: AppConstants.textPrimary,
        ),
      ),
      action: action,
      behavior: SnackBarBehavior.floating,
      width: 420,
      duration: const Duration(seconds: 5),
      backgroundColor: AppConstants.surfaceRaised,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: AppConstants.border),
      ),
    );
  }
}
