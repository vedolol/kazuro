import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/core/theme/dynamic_theme_provider.dart';
import 'package:ascent_core/presentation/ui.dart';

/// Gives [builder] a ScrollController that lives as long as this widget.
class ScrollControllerScope extends StatefulWidget {
  final Widget Function(BuildContext context, ScrollController controller)
  builder;

  const ScrollControllerScope({super.key, required this.builder});

  @override
  State<ScrollControllerScope> createState() => _ScrollControllerScopeState();
}

class _ScrollControllerScopeState extends State<ScrollControllerScope> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _controller);
}

/// The top bar of a collection page: see-through over the header, then
/// filling with the header's color and showing the title once it scrolls
/// away.
class CollectionAppBar extends ConsumerWidget implements PreferredSizeWidget {
  final ScrollController controller;
  final String title;
  final String? coverUrl;
  final Color? color;
  final List<Widget> actions;

  const CollectionAppBar({
    super.key,
    required this.controller,
    required this.title,
    this.coverUrl,
    this.color,
    this.actions = const [],
  });

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:tone, accent: _) = watchCoverColors(ref, coverUrl, fallback: color);
    final filled = Color.alphaBlend(
      toneDown(tone ?? AppConstants.surfaceRaised).withOpacity(0.55),
      AppConstants.background,
    );
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final offset = controller.hasClients ? controller.offset : 0.0;
        final t = ((offset - 180) / 80).clamp(0.0, 1.0);
        return AppBar(
          backgroundColor: filled.withOpacity(t),
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          title: Opacity(
            opacity: t,
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: AppFont.title,
                fontWeight: FontWeight.w700,
                color: AppConstants.textPrimary,
              ),
            ),
          ),
          actions: actions,
        );
      },
    );
  }
}

/// The top of a phone collection page (playlist, album, Liked songs…): a
/// large cover on a wash of its color, then the title, details and actions.
///
/// Meant for a Scaffold with `extendBodyBehindAppBar`, so it starts under
/// a see-through [CollectionAppBar].
class CollectionHeader extends ConsumerWidget {
  final Widget Function(double size) cover;
  final String? coverUrl;
  final Color? color;
  final String title;

  /// Under the title, e.g. the album's artist.
  final Widget? subtitle;
  final List<String> details;
  final String? description;

  /// The buttons; get the accent taken from the cover.
  final Widget Function(Color accent)? actions;

  /// Shown above the actions.
  final Widget? note;

  /// Gray bars in place of the text while the page loads.
  final bool loading;

  const CollectionHeader({
    super.key,
    required this.cover,
    required this.title,
    this.coverUrl,
    this.color,
    this.subtitle,
    this.details = const [],
    this.description,
    this.actions,
    this.note,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:tone, :accent) = watchCoverColors(ref, coverUrl, fallback: color);
    final detailText = details.where((d) => d.isNotEmpty).join(' · ');
    final about = description?.trim() ?? '';

    return HeroBackdrop(
      color: tone,
      child: Padding(
        // The body's top padding already includes the app bar
        padding: EdgeInsets.fromLTRB(
          20,
          MediaQuery.paddingOf(context).top + 4,
          20,
          12,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: LayoutBuilder(
                builder: (context, box) {
                  final size = (box.maxWidth * 0.62).clamp(160.0, 260.0);
                  return DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.5),
                          blurRadius: 28,
                          offset: const Offset(0, 12),
                        ),
                      ],
                    ),
                    child: cover(size),
                  );
                },
              ),
            ),
            const SizedBox(height: 22),
            if (loading)
              const SkeletonPulse(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SkeletonBox(width: 230, height: 26, radius: 6),
                    SizedBox(height: 12),
                    SkeletonBox(width: 140, height: 13),
                    SizedBox(height: 8),
                    SkeletonBox(width: 180, height: 11),
                  ],
                ),
              )
            else
              Text(
                title,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: AppText.pageTitle.copyWith(
                  fontWeight: FontWeight.w800,
                  height: 1.12,
                ),
              ),
            if (subtitle != null) ...[const SizedBox(height: 6), subtitle!],
            if (detailText.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(detailText, style: AppText.meta),
            ],
            if (about.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                about,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: AppText.meta.copyWith(height: 1.4),
              ),
            ],
            if (note != null) ...[const SizedBox(height: 8), note!],
            if (actions != null) ...[
              const SizedBox(height: 16),
              actions!(accent),
            ],
          ],
        ),
      ),
    );
  }
}

/// The wide Play and Shuffle buttons of a phone collection page.
class PlayShuffleButtons extends StatelessWidget {
  final Color accent;
  final VoidCallback onPlay;
  final VoidCallback onShuffle;

  /// An extra button after the two, e.g. Radio.
  final Widget? trailing;

  const PlayShuffleButtons({
    super.key,
    required this.accent,
    required this.onPlay,
    required this.onShuffle,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: AppConstants.background,
              minimumSize: const Size.fromHeight(46),
            ),
            icon: const Icon(LucideIcons.play, size: 18, fill: 1),
            label: const Text(
              'Play',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            onPressed: onPlay,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.white.withOpacity(0.1),
              foregroundColor: AppConstants.textPrimary,
              minimumSize: const Size.fromHeight(46),
            ),
            icon: const Icon(LucideIcons.shuffle, size: 18),
            label: const Text(
              'Shuffle',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            onPressed: onShuffle,
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 4), trailing!],
      ],
    );
  }
}
