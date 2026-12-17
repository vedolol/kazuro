import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/application/discovery_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/core/theme/dynamic_theme_provider.dart';
import 'package:ascent_core/presentation/ui.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:ascent_core/application/artist_credits.dart';
import 'package:ascent_core/presentation/artists_text.dart';

import '../pages/album_page.dart';

const _device = MethodChannel('ascent/device');

/// Opens a web page in the phone's browser.
void openInBrowser(String url) {
  if (!url.startsWith('https://') && !url.startsWith('http://')) return;
  _device.invokeMethod('openUrl', {'url': url}).catchError((_) => null);
}

// -----------------------------------------------------------------------------
// New releases (home)

class NewReleasesShelf extends ConsumerWidget {
  const NewReleasesShelf({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final releases = ref.watch(newReleasesProvider).value ?? const [];
    if (releases.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 10),
            child: Text(
              'New releases for you',
              style: TextStyle(
                fontSize: AppFont.heading,
                fontWeight: FontWeight.w700,
                color: AppConstants.textPrimary,
              ),
            ),
          ),
          SizedBox(
            height: 222,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              itemCount: releases.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, i) {
                final release = releases[i];
                final album = release.album;
                final heroTag = 'release-$i-${album.deezerId}';
                return GestureDetector(
                  onTap: () => openAlbumPage(
                    context,
                    album.deezerId,
                    coverUrl: album.coverUrl,
                    heroTag: heroTag,
                  ),
                  child: SizedBox(
                    width: 160,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Hero(
                          tag: heroTag,
                          child: Artwork(
                            url: album.coverUrl,
                            size: 160,
                            radius: 8,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          album.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: AppFont.caption,
                            fontWeight: FontWeight.w600,
                            color: AppConstants.textPrimary,
                          ),
                        ),
                        Text(
                          '${switch (album.type) {
                            'single' => 'Single',
                            'ep' => 'EP',
                            _ => 'Album',
                          }} · ${release.artistName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: AppFont.small,
                            color: AppConstants.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Credits

Future<void> showCreditsSheet(BuildContext context, MusicTrack track) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppConstants.surfaceRaised,
    builder: (_) => _CreditsSheet(track: track),
  );
}

class _CreditsSheet extends ConsumerWidget {
  final MusicTrack track;
  const _CreditsSheet({required this.track});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final credits = ref.watch(creditsProvider(track));
    final artists = watchArtistNames(ref, track);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.92,
      builder: (context, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
        children: [
          Row(
            children: [
              Artwork(url: track.artUrl, size: 48, radius: 5),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Credits',
                      style: TextStyle(
                        fontSize: AppFont.heading,
                        fontWeight: FontWeight.w700,
                        color: AppConstants.textPrimary,
                      ),
                    ),
                    Text(
                      '${track.title} · $artists',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: AppFont.caption,
                        color: AppConstants.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          ...credits.when(
            loading: () => const [SkeletonLines(count: 6, spacing: 16)],
            error: (_, _) => const [Text("Couldn't load the credits.")],
            data: (c) => [
              for (final e in c.roles.entries)
                if (e.value.isNotEmpty) _credit(e.key, e.value.join('\n')),
              if (!c.roles.keys.any(
                (r) => r.startsWith('Written') || r.startsWith('Produced'),
              ))
                const Padding(
                  padding: EdgeInsets.only(bottom: 14),
                  child: Text(
                    'No writer or producer credits are listed for this song yet.',
                    style: TextStyle(
                      fontSize: AppFont.caption,
                      color: AppConstants.textTertiary,
                    ),
                  ),
                ),
              if (c.releaseDate != null) _credit('Released', c.releaseDate!),
              if (c.label != null && c.label!.isNotEmpty)
                _credit('Label', c.label!),
              if (c.bpm != null) _credit('Tempo', '${c.bpm!.round()} BPM'),
              const Text(
                'Sources: Deezer and MusicBrainz',
                style: TextStyle(
                  fontSize: AppFont.small,
                  color: AppConstants.textTertiary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static Widget _credit(String role, String names) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          role,
          style: const TextStyle(
            fontSize: AppFont.small,
            fontWeight: FontWeight.w600,
            color: AppConstants.textTertiary,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          names,
          style: const TextStyle(
            fontSize: AppFont.bodyLarge,
            height: 1.45,
            color: AppConstants.textPrimary,
          ),
        ),
      ],
    ),
  );
}

// -----------------------------------------------------------------------------
// Sleep timer

Future<void> showSleepTimerSheet(BuildContext context, WidgetRef ref) {
  final player = ref.read(audioPlayerProvider);
  final controller = ref.read(audioPlayerProvider.notifier);
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: AppConstants.surfaceRaised,
    builder: (sheet) {
      void pick(Duration? d, {bool endOfTrack = false}) {
        controller.setSleepTimer(d, endOfTrack: endOfTrack);
        Navigator.of(sheet).pop();
      }

      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(24, 16, 24, 8),
                child: Row(
                  children: [
                    Icon(LucideIcons.moon, size: 20),
                    SizedBox(width: 12),
                    Text(
                      'Sleep timer',
                      style: TextStyle(
                        fontSize: AppFont.heading,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              for (final m in const [5, 15, 30, 45, 60, 90])
                ListTile(
                  title: Text(
                    m < 60 ? '$m minutes' : (m == 60 ? '1 hour' : '1.5 hours'),
                  ),
                  onTap: () => pick(Duration(minutes: m)),
                ),
              ListTile(
                title: const Text('End of this song'),
                onTap: () => pick(null, endOfTrack: true),
              ),
              if (player.sleepTimerOn)
                ListTile(
                  leading: const Icon(LucideIcons.x),
                  title: const Text('Turn off'),
                  onTap: () => pick(null),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
    },
  );
}

// -----------------------------------------------------------------------------
// Lyric line as an image

Future<void> showLyricShare(
  BuildContext context,
  MusicTrack track,
  String line,
) {
  return showDialog<void>(
    context: context,
    useRootNavigator: true,
    builder: (_) => _LyricShareDialog(track: track, line: line),
  );
}

class _LyricShareDialog extends ConsumerStatefulWidget {
  final MusicTrack track;
  final String line;
  const _LyricShareDialog({required this.track, required this.line});

  @override
  ConsumerState<_LyricShareDialog> createState() => _LyricShareDialogState();
}

class _LyricShareDialogState extends ConsumerState<_LyricShareDialog> {
  final _key = GlobalKey();
  bool _busy = false;

  Future<void> _share() async {
    setState(() => _busy = true);
    try {
      final boundary =
          _key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final dir = await getTemporaryDirectory();
      final file = File(
        p.join(dir.path, 'lyric_${DateTime.now().millisecondsSinceEpoch}.png'),
      );
      await file.writeAsBytes(bytes!.buffer.asUint8List());
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'image/png')],
          text:
              '${widget.track.title} – ${artistNamesOf(widget.track, ref.read(artistCreditsProvider))}',
        ),
      );
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      debugPrint('[LyricShare] $e');
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = ref.watch(dynamicThemeProvider).dominantColor;
    final hsl = HSLColor.fromColor(color);
    return Dialog(
      backgroundColor: AppConstants.surfaceRaised,
      insetPadding: const EdgeInsets.all(20),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: RepaintBoundary(
                key: _key,
                child: Container(
                  width: 320,
                  constraints: const BoxConstraints(minHeight: 320),
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        hsl
                            .withLightness(hsl.lightness.clamp(0.28, 0.42))
                            .toColor(),
                        hsl.withLightness(0.1).toColor(),
                      ],
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        LucideIcons.quote,
                        size: 26,
                        color: Colors.white.withOpacity(0.5),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        widget.line,
                        style: TextStyle(
                          fontSize: widget.line.length > 90
                              ? AppFont.heading
                              : AppFont.headline,
                          height: 1.25,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 26),
                      Row(
                        children: [
                          Artwork(
                            url: widget.track.artUrl,
                            size: 42,
                            radius: 5,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  widget.track.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: AppFont.body,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                                ArtistsText(
                                  widget.track,
                                  style: TextStyle(
                                    fontSize: AppFont.caption,
                                    color: Colors.white.withOpacity(0.75),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  icon: const Icon(LucideIcons.share2, size: 18),
                  label: const Text('Share'),
                  onPressed: _busy ? null : _share,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
