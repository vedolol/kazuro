import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/discovery_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/presentation/ui.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:ascent_core/application/artist_credits.dart';

/// Who made a song: performers, writers, producers and more.
class CreditsDialog extends ConsumerWidget {
  final MusicTrack track;

  const CreditsDialog({super.key, required this.track});

  static Future<void> show(BuildContext context, MusicTrack track) =>
      showDialog(
        context: context,
        builder: (_) => CreditsDialog(track: track),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final credits = ref.watch(creditsProvider(track));
    final artists = watchArtistNames(ref, track);
    return AppearanceDialog(
      child: SizedBox(
        width: 440,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 12, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Artwork(url: track.artUrl, size: 44, radius: 4),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Credits',
                          style: TextStyle(
                            fontSize: AppFont.title,
                            fontWeight: FontWeight.w600,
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
                  IconAction(
                    icon: LucideIcons.x,
                    size: 16,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 460),
                child: credits.when(
                  loading: () => const SkeletonLines(
                    count: 6,
                    spacing: 16,
                    padding: EdgeInsets.symmetric(vertical: 8),
                  ),
                  error: (_, _) => const _Muted("Couldn't load the credits."),
                  data: (c) {
                    final facts = [
                      if (c.releaseDate != null) ('Released', c.releaseDate!),
                      if (c.label != null && c.label!.isNotEmpty)
                        ('Label', c.label!),
                      if (c.bpm != null) ('Tempo', '${c.bpm!.round()} BPM'),
                      if (c.isrc != null) ('ISRC', c.isrc!),
                    ];
                    return SingleChildScrollView(
                      padding: const EdgeInsets.only(right: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final entry in c.roles.entries)
                            if (entry.value.isNotEmpty)
                              _Credit(entry.key, entry.value.join('\n')),
                          if (!c.roles.keys.any(
                            (r) =>
                                r.startsWith('Written') ||
                                r.startsWith('Produced'),
                          ))
                            const Padding(
                              padding: EdgeInsets.only(bottom: 14),
                              child: _Muted(
                                'No writer or producer credits are listed '
                                'for this song yet.',
                              ),
                            ),
                          if (facts.isNotEmpty) ...[
                            const Divider(color: AppConstants.border),
                            const SizedBox(height: 10),
                            for (final (k, v) in facts) _Credit(k, v),
                          ],
                          const SizedBox(height: 4),
                          const _Muted('Sources: Deezer and MusicBrainz'),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Credit extends StatelessWidget {
  final String role;
  final String names;
  const _Credit(this.role, this.names);

  @override
  Widget build(BuildContext context) {
    return Padding(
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
          SelectableText(
            names,
            style: const TextStyle(
              fontSize: AppFont.body,
              height: 1.45,
              color: AppConstants.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _Muted extends StatelessWidget {
  final String text;
  const _Muted(this.text);

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      fontSize: AppFont.caption,
      color: AppConstants.textTertiary,
    ),
  );
}
