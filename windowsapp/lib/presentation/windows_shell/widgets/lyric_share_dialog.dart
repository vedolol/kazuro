import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path/path.dart' as p;

import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/core/theme/dynamic_theme_provider.dart';
import 'package:ascent_core/presentation/ui.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:ascent_core/presentation/artists_text.dart';

import 'track_context_menu.dart';

/// Turns a lyric line into a picture card to share: copied to the
/// clipboard (paste it anywhere) or saved as a PNG.
class LyricShareDialog extends ConsumerStatefulWidget {
  final MusicTrack track;
  final String line;

  const LyricShareDialog({super.key, required this.track, required this.line});

  static Future<void> show(
    BuildContext context,
    MusicTrack track,
    String line,
  ) => showDialog(
    context: context,
    builder: (_) => LyricShareDialog(track: track, line: line),
  );

  @override
  ConsumerState<LyricShareDialog> createState() => _LyricShareDialogState();
}

class _LyricShareDialogState extends ConsumerState<LyricShareDialog> {
  final _cardKey = GlobalKey();
  bool _busy = false;

  /// The card as a PNG file in the temp folder.
  Future<File?> _render() async {
    final boundary =
        _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return null;
    final image = await boundary.toImage(pixelRatio: 3);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (bytes == null) return null;
    final file = File(
      p.join(
        Directory.systemTemp.path,
        'ascent_lyric_${DateTime.now().millisecondsSinceEpoch}.png',
      ),
    );
    await file.writeAsBytes(bytes.buffer.asUint8List());
    return file;
  }

  Future<void> _copy() async {
    setState(() => _busy = true);
    try {
      final file = await _render();
      if (file == null) throw StateError('render failed');
      // Flutter can't put images on the Windows clipboard; .NET can
      final path = file.path.replaceAll("'", "''");
      final result = await Process.run('powershell', [
        '-NoProfile',
        '-STA',
        '-Command',
        'Add-Type -AssemblyName System.Windows.Forms; '
            'Add-Type -AssemblyName System.Drawing; '
            "\$img = [System.Drawing.Image]::FromFile('$path'); "
            '[System.Windows.Forms.Clipboard]::SetImage(\$img); '
            '\$img.Dispose()',
      ]);
      if (result.exitCode != 0) throw StateError('${result.stderr}');
      if (mounted) showToast(context, 'Image copied, paste it anywhere');
    } catch (e) {
      debugPrint('[LyricShare] Copy failed: $e');
      if (mounted) showToast(context, "Couldn't copy the image");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      final file = await _render();
      if (file == null) throw StateError('render failed');
      final home =
          Platform.environment['USERPROFILE'] ?? Directory.current.path;
      final folder = Directory(p.join(home, 'Pictures', 'Kazuro'));
      await folder.create(recursive: true);
      final name = '${widget.track.artist} - ${widget.track.title}'.replaceAll(
        RegExp(r'[<>:"/\\|?*\x00-\x1F]'),
        '_',
      );
      var target = p.join(folder.path, '$name.png');
      for (var i = 2; File(target).existsSync(); i++) {
        target = p.join(folder.path, '$name ($i).png');
      }
      await file.copy(target);
      await Process.run('explorer.exe', ['/select,', target]);
      if (mounted) showToast(context, 'Saved to Pictures\\Kazuro');
    } catch (e) {
      debugPrint('[LyricShare] Save failed: $e');
      if (mounted) showToast(context, "Couldn't save the image");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = ref.watch(dynamicThemeProvider);
    return AppearanceDialog(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // The image itself is square-cornered: the Windows clipboard
            // drops transparency, which turned rounded corners white when
            // pasted. Only the preview here is rounded.
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: RepaintBoundary(
                key: _cardKey,
                child: _LyricCard(
                  track: widget.track,
                  line: widget.line,
                  color: theme.dominantColor,
                ),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                PillButton(
                  label: 'Cancel',
                  onPressed: () => Navigator.of(context).pop(),
                ),
                const SizedBox(width: 8),
                PillButton(
                  label: 'Save image',
                  icon: LucideIcons.imageDown,
                  onPressed: _busy ? () {} : _save,
                ),
                const SizedBox(width: 8),
                PillButton(
                  label: 'Copy image',
                  icon: LucideIcons.clipboardCopy,
                  primary: true,
                  onPressed: _busy ? () {} : _copy,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The picture itself: the song's colour, the line in big type, and the
/// song underneath.
class _LyricCard extends StatelessWidget {
  final MusicTrack track;
  final String line;
  final Color color;

  const _LyricCard({
    required this.track,
    required this.line,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final hsl = HSLColor.fromColor(color);
    final top = hsl.withLightness(hsl.lightness.clamp(0.28, 0.42)).toColor();
    final bottom = hsl.withLightness(0.1).toColor();
    return Container(
      width: 360,
      constraints: const BoxConstraints(minHeight: 360),
      padding: const EdgeInsets.fromLTRB(26, 26, 26, 22),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [top, bottom],
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            LucideIcons.quote,
            size: 28,
            color: Colors.white.withOpacity(0.5),
          ),
          const SizedBox(height: 18),
          Text(
            line,
            style: TextStyle(
              fontSize: line.length > 90 ? AppFont.headline : AppFont.display,
              height: 1.25,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 28),
          Row(
            children: [
              Artwork(url: track.artUrl, size: 44, radius: 5),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: AppFont.body,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    ArtistsText(
                      track,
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
    );
  }
}
