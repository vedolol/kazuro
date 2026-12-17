import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_core/application/playlist_import_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';

import 'collection_page.dart';
import '../shell_state.dart';

/// Import a Spotify / YouTube playlist from a pasted link.
class ImportPage extends ConsumerStatefulWidget {
  const ImportPage({super.key});

  @override
  ConsumerState<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends ConsumerState<ImportPage> {
  final _ctrl = TextEditingController();
  bool _showMissing = false;
  String? _target;

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      ref.read(playlistImportProvider.notifier).reset();
      // Most people arrive with the link already copied
      final clip = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
      if (mounted &&
          _ctrl.text.isEmpty &&
          (clip.contains('spotify') || clip.contains('youtu'))) {
        setState(() => _ctrl.text = clip.trim());
      }
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _start() {
    FocusScope.of(context).unfocus();
    ref
        .read(playlistImportProvider.notifier)
        .import(_ctrl.text, intoPlaylistId: _target);
  }

  @override
  Widget build(BuildContext context) {
    final import = ref.watch(playlistImportProvider);
    const muted = TextStyle(
      fontSize: AppFont.body,
      height: 1.45,
      color: AppConstants.textSecondary,
    );
    const heading = TextStyle(
      fontSize: AppFont.title,
      fontWeight: FontWeight.w700,
      color: AppConstants.textPrimary,
    );
    final buttonStyle = FilledButton.styleFrom(
      backgroundColor: AppConstants.textPrimary,
      foregroundColor: AppConstants.background,
      minimumSize: const Size.fromHeight(48),
    );

    final List<Widget> body;
    switch (import.stage) {
      case ImportStage.idle:
      case ImportStage.failed:
        body = [
          const Text(
            'Paste a link to a Spotify playlist or album, or a YouTube / YouTube Music playlist.',
            style: muted,
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _ctrl,
            maxLines: 2,
            minLines: 1,
            keyboardType: TextInputType.url,
            style: const TextStyle(
              fontSize: AppFont.bodyLarge,
              color: AppConstants.textPrimary,
            ),
            decoration: InputDecoration(
              hintText: 'https://open.spotify.com/playlist/…',
              hintStyle: const TextStyle(color: AppConstants.textTertiary),
              filled: true,
              fillColor: Colors.white.withOpacity(0.06),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Builder(
            builder: (context) {
              final playlists = ref.watch(libraryControllerProvider).playlists;
              return DropdownButtonFormField<String?>(
                value: playlists.any((p) => p.id == _target) ? _target : null,
                isExpanded: true,
                dropdownColor: AppConstants.surface,
                decoration: InputDecoration(
                  labelText: 'Import into',
                  filled: true,
                  fillColor: Colors.white.withOpacity(0.06),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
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
                onChanged: (v) => setState(() => _target = v),
              );
            },
          ),
          if (import.error != null) ...[
            const SizedBox(height: 12),
            Text(
              import.error!,
              style: const TextStyle(
                fontSize: AppFont.body,
                color: AppConstants.liked,
              ),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            style: buttonStyle,
            icon: const Icon(LucideIcons.import, size: 18),
            label: const Text(
              'Import',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            onPressed: _start,
          ),
        ];
      case ImportStage.reading:
      case ImportStage.matching:
        final reading = import.stage == ImportStage.reading;
        body = [
          Text(
            reading ? 'Reading the playlist…' : import.name ?? '',
            style: heading,
          ),
          const SizedBox(height: 16),
          LinearProgressIndicator(
            value: reading || import.total == 0
                ? null
                : import.processed / import.total,
            minHeight: 5,
            borderRadius: BorderRadius.circular(3),
            color: AppConstants.textPrimary,
            backgroundColor: Colors.white.withOpacity(0.1),
          ),
          const SizedBox(height: 10),
          Text(
            reading
                ? 'This takes a few seconds.'
                : 'Finding songs: ${import.processed} of ${import.total}',
            style: muted,
          ),
          const SizedBox(height: 6),
          const Text(
            'You can leave this page; the import keeps going.',
            style: muted,
          ),
        ];
      case ImportStage.done:
        body = [
          Text(
            _target != null && import.playlist?.id == _target
                ? 'Added to "${import.playlist?.name}"'
                : 'Imported "${import.name}"',
            style: heading,
          ),
          const SizedBox(height: 8),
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
            TextButton(
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                alignment: Alignment.centerLeft,
              ),
              onPressed: () => setState(() => _showMissing = !_showMissing),
              child: Text(
                _showMissing ? 'Hide missing songs' : 'Show missing songs',
              ),
            ),
            if (_showMissing) ...[
              for (final m in import.missing) Text(m, style: muted),
            ],
          ],
          const SizedBox(height: 16),
          FilledButton(
            style: buttonStyle,
            onPressed: () {
              final playlist = import.playlist;
              if (playlist == null) return;
              Navigator.of(context).pushReplacement(
                MaterialPageRoute(
                  builder: (_) => CollectionPage(
                    kind: CollectionKind.playlist,
                    playlistId: playlist.id,
                  ),
                ),
              );
            },
            child: const Text(
              'Open playlist',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          TextButton(
            onPressed: () {
              _ctrl.clear();
              ref.read(playlistImportProvider.notifier).reset();
            },
            child: const Text('Import another'),
          ),
        ];
    }

    return Scaffold(
      appBar: AppBar(
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Import a playlist',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(20, 8, 20, bottomInset(context)),
        children: body,
      ),
    );
  }
}
