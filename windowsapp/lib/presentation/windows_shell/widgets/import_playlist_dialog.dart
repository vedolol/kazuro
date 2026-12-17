import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_core/application/playlist_import_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/presentation/ui.dart';

/// Paste a Spotify / YouTube playlist link and import it.
class ImportPlaylistDialog extends ConsumerStatefulWidget {
  const ImportPlaylistDialog({super.key});

  static Future<void> show(BuildContext context) => showDialog(
    context: context,
    builder: (_) => const ImportPlaylistDialog(),
  );

  @override
  ConsumerState<ImportPlaylistDialog> createState() =>
      _ImportPlaylistDialogState();
}

class _ImportPlaylistDialogState extends ConsumerState<ImportPlaylistDialog> {
  final _ctrl = TextEditingController();
  bool _showMissing = false;
  String? _target;

  @override
  void initState() {
    super.initState();
    // A finished or failed import from last time shouldn't greet the user
    Future.microtask(() => ref.read(playlistImportProvider.notifier).reset());
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final import = ref.watch(playlistImportProvider);
    const muted = TextStyle(
      fontSize: AppFont.caption,
      height: 1.4,
      color: AppConstants.textSecondary,
    );

    final Widget body;
    switch (import.stage) {
      case ImportStage.idle:
      case ImportStage.failed:
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Paste a link to a Spotify playlist or album, or a YouTube / YouTube Music playlist.',
              style: muted,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _ctrl,
              autofocus: true,
              style: const TextStyle(
                fontSize: AppFont.body,
                color: AppConstants.textPrimary,
              ),
              decoration: InputDecoration(
                hintText: 'https://open.spotify.com/playlist/…',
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
              onSubmitted: (v) =>
                  ref
                      .read(playlistImportProvider.notifier)
                      .import(v, intoPlaylistId: _target),
            ),

            const SizedBox(height: 12),
            _TargetPicker(
              value: _target,
              onChanged: (v) => setState(() => _target = v),
            ),
            if (import.error != null) ...[
              const SizedBox(height: 10),
              Text(
                import.error!,
                style: const TextStyle(
                  fontSize: AppFont.caption,
                  color: AppConstants.liked,
                ),
              ),
            ],
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerRight,
              child: PillButton(
                label: 'Import',
                icon: LucideIcons.import,
                primary: true,
                onPressed: () => ref
                    .read(playlistImportProvider.notifier)
                    .import(_ctrl.text, intoPlaylistId: _target),
              ),
            ),
          ],
        );
      case ImportStage.reading:
      case ImportStage.matching:
        final reading = import.stage == ImportStage.reading;
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              reading ? 'Reading the playlist…' : import.name ?? '',
              style: const TextStyle(
                fontSize: AppFont.bodyLarge,
                fontWeight: FontWeight.w600,
                color: AppConstants.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            LinearProgressIndicator(
              value: reading || import.total == 0
                  ? null
                  : import.processed / import.total,
              minHeight: 4,
              borderRadius: BorderRadius.circular(2),
              color: AppConstants.textPrimary,
              backgroundColor: Colors.white.withOpacity(0.1),
            ),
            const SizedBox(height: 8),
            Text(
              reading
                  ? 'This takes a few seconds.'
                  : 'Finding songs: ${import.processed} of ${import.total}',
              style: muted,
            ),
          ],
        );
      case ImportStage.done:
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _target != null && import.playlist?.id == _target
                  ? 'Added to "${import.playlist?.name}"'
                  : 'Imported "${import.name}"',
              style: const TextStyle(
                fontSize: AppFont.bodyLarge,
                fontWeight: FontWeight.w600,
                color: AppConstants.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              '${import.matched} ${import.matched == 1 ? 'song' : 'songs'} added'
              '${import.missing.isEmpty ? '.' : ', ${import.missing.length} couldn\'t be found.'}',
              style: muted,
            ),
            if (import.notRead > 0) ...[
              const SizedBox(height: 6),
              Text(
                'Spotify only shares the first 100 songs of a playlist without logging in, '
                'so the last ${import.notRead} weren\'t imported.',
                style: muted,
              ),
            ],
            if (import.missing.isNotEmpty) ...[
              const SizedBox(height: 8),
              GestureDetector(
                onTap: () => setState(() => _showMissing = !_showMissing),
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: Text(
                    _showMissing ? 'Hide missing songs' : 'Show missing songs',
                    style: const TextStyle(
                      fontSize: AppFont.caption,
                      fontWeight: FontWeight.w600,
                      color: AppConstants.textPrimary,
                    ),
                  ),
                ),
              ),
              if (_showMissing)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 160),
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.only(top: 6),
                    children: [
                      for (final m in import.missing) Text(m, style: muted),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerRight,
              child: PillButton(
                label: 'Open playlist',
                primary: true,
                onPressed: () {
                  final playlist = import.playlist;
                  Navigator.of(context).pop();
                  if (playlist != null) {
                    ref
                        .read(libraryControllerProvider.notifier)
                        .navigateTo(
                          ActiveView.playlistDetail,
                          playlistId: playlist.id,
                        );
                  }
                },
              ),
            ),
          ],
        );
    }

    return AppearanceDialog(
      child: SizedBox(
        width: 460,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 18, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Import a playlist',
                      style: TextStyle(
                        fontSize: AppFont.heading,
                        fontWeight: FontWeight.w700,
                        color: AppConstants.textPrimary,
                      ),
                    ),
                  ),
                  // Closing doesn't stop an import; it finishes in the background
                  IconAction(
                    icon: LucideIcons.x,
                    size: 16,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Padding(padding: const EdgeInsets.only(right: 8), child: body),
            ],
          ),
        ),
      ),
    );
  }
}

/// Chooses between a new playlist and one of the existing playlists.
class _TargetPicker extends ConsumerWidget {
  final String? value;
  final ValueChanged<String?> onChanged;

  const _TargetPicker({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlists = ref.watch(libraryControllerProvider).playlists;
    return DropdownButtonFormField<String?>(
      value: playlists.any((p) => p.id == value) ? value : null,
      isExpanded: true,
      dropdownColor: AppConstants.surface,
      style: const TextStyle(
        fontSize: AppFont.body,
        color: AppConstants.textPrimary,
      ),
      decoration: InputDecoration(
        labelText: 'Import into',
        isDense: true,
        filled: true,
        fillColor: Colors.white.withOpacity(0.06),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: BorderSide.none,
        ),
      ),
      items: [
        const DropdownMenuItem<String?>(
          value: null,
          child: Text('A new playlist'),
        ),
        for (final p in playlists)
          DropdownMenuItem<String?>(
            value: p.id,
            child: Text(p.name, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: onChanged,
    );
  }
}
