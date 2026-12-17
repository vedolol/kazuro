import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/application/lyrics_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/core/theme/dynamic_theme_provider.dart';
import 'package:ascent_core/presentation/ui.dart';

import '../../../application/navigation_controller.dart';
import 'fullscreen_showcase_overlay.dart';
import 'word_synced_lyric_widget.dart';

/// The Lyrics tab: the playing song on the left, its synced lyrics big on
/// the right.
class LyricsPage extends ConsumerWidget {
  const LyricsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hasTrack = ref.watch(audioPlayerProvider.select((p) => p.hasTrack));
    final hasLyrics = ref.watch(
      lyricsControllerProvider.select((l) => l.hasLyrics),
    );
    final accent = ref.watch(dynamicThemeProvider.select((t) => t.accentColor));
    if (!hasTrack) {
      return const EmptyState(
        icon: LucideIcons.micVocal,
        title: 'Nothing playing',
        message: 'Play a song and its lyrics show up here, word by word.',
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth > 1100;
        return Padding(
          padding: EdgeInsets.fromLTRB(wide ? 56 : 32, 8, wide ? 56 : 32, 8),
          child: Row(
            children: [
              if (wide || !hasLyrics)
                Expanded(
                  flex: 5,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 400),
                      child: NowPlayingColumn(
                        accent: accent,
                        onClose: ref.read(navigationProvider.notifier).goBack,
                        idle: false,
                      ),
                    ),
                  ),
                ),
              if (hasLyrics) ...[
                if (wide) const SizedBox(width: 56),
                const Expanded(
                  flex: 7,
                  child: WordSyncedLyricWidget(
                    isFullscreenMode: true,
                    fontSize: AppFont.display,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
