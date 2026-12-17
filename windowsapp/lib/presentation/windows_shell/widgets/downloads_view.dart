import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../application/download_controller.dart';

import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/presentation/ui.dart';
import 'package:ascent_core/application/artist_credits.dart';

/// Library > Downloads: songs being downloaded (with progress) and the ones
/// saved before.
class DownloadsView extends ConsumerWidget {
  const DownloadsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final downloads = ref.watch(downloadControllerProvider);
    final controller = ref.read(downloadControllerProvider.notifier);
    final jobs = downloads.jobs.values.toList()
      ..sort((a, b) {
        // Running first, then newest
        if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
        return b.at.compareTo(a.at);
      });
    final folder = downloads.folder ?? DownloadController.defaultFolder();
    final active = jobs.where((j) => j.isActive).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Downloads',
          subtitle: [
            if (active > 0) '$active downloading',
            if (folder != null) 'Saving to $folder',
          ].join(' · '),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (folder != null)
                PillButton(
                  label: 'Open folder',
                  icon: LucideIcons.folderOpen,
                  onPressed: () => DownloadController.openFolder(folder),
                ),
              const SizedBox(width: 8),
              PillButton(
                label: 'Change folder',
                icon: LucideIcons.folderCog,
                onPressed: () async {
                  try {
                    final picked = await FilePicker.getDirectoryPath(
                      dialogTitle: 'Choose where to save songs',
                    );
                    if (picked != null) controller.setFolder(picked);
                  } catch (_) {
                    if (context.mounted) {
                      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                        const SnackBar(
                          content: Text("Couldn't open the folder picker"),
                        ),
                      );
                    }
                  }
                },
              ),
              if (jobs.any((j) => !j.isActive)) ...[
                const SizedBox(width: 8),
                PillButton(
                  label: 'Clear list',
                  onPressed: controller.clearFinished,
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: jobs.isEmpty
              ? const EmptyState(
                  icon: LucideIcons.download,
                  title: 'No downloads yet',
                  message:
                      'Right-click a song and choose Download, or use the '
                      'download button next to the song playing.',
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                  itemCount: jobs.length,
                  itemBuilder: (_, i) => _DownloadRow(job: jobs[i]),
                ),
        ),
      ],
    );
  }
}

class _DownloadRow extends ConsumerStatefulWidget {
  final DownloadJob job;
  const _DownloadRow({required this.job});

  @override
  ConsumerState<_DownloadRow> createState() => _DownloadRowState();
}

class _DownloadRowState extends ConsumerState<_DownloadRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final job = widget.job;
    final artists = watchArtistNames(ref, job.track);
    final controller = ref.read(downloadControllerProvider.notifier);
    final speedLabel = (job.speed - 1.0).abs() < 0.005
        ? ''
        : ' · ${job.speed.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '')}×';
    final format =
        '${job.format == DownloadFormat.mp3 ? 'MP3' : 'Original'}$speedLabel';
    final status = switch (job.stage) {
      DownloadStage.finding => 'Finding the song…',
      DownloadStage.preparingConverter =>
        'Getting the MP3 converter… ${_pct(job.progress)}',
      DownloadStage.downloading => 'Downloading… ${_pct(job.progress)}',
      DownloadStage.converting => 'Converting to $format…',
      DownloadStage.done => '$format · ${job.path ?? ''}',
      DownloadStage.failed => job.error ?? "Couldn't download",
    };

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Container(
        height: 64,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: _hovered ? AppConstants.hover : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          children: [
            Artwork(url: job.track.artUrl, size: 44, radius: 4),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${job.track.title} · $artists',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppFont.body,
                      fontWeight: FontWeight.w500,
                      color: AppConstants.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    status,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppFont.caption,
                      color: job.stage == DownloadStage.failed
                          ? AppConstants.danger
                          : AppConstants.textSecondary,
                    ),
                  ),
                  if (job.isActive) ...[
                    const SizedBox(height: 5),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        value: job.progress,
                        minHeight: 3,
                        color: AppConstants.textPrimary,
                        backgroundColor: AppConstants.border,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            if (job.stage == DownloadStage.done && job.path != null)
              IconAction(
                icon: LucideIcons.folderSearch,
                size: 17,
                tooltip: 'Show in folder',
                onPressed: () => DownloadController.showInFolder(job.path!),
              ),
            if (job.stage == DownloadStage.failed)
              IconAction(
                icon: LucideIcons.rotateCw,
                size: 17,
                tooltip: 'Try again',
                onPressed: () => controller.retry(job.track.id),
              ),
            if (!job.isActive)
              IconAction(
                icon: LucideIcons.x,
                size: 17,
                tooltip: 'Remove from list (keeps the file)',
                onPressed: () => controller.remove(job.track.id),
              ),
          ],
        ),
      ),
    );
  }

  static String _pct(double? p) => p == null ? '' : '${(p * 100).round()}%';
}
