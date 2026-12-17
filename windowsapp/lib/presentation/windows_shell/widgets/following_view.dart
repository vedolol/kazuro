import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/artist_controller.dart';
import 'package:ascent_core/application/discovery_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/presentation/ui.dart';
import 'package:ascent_core/domain/models/artist_profile.dart';

/// Opens a web page in the default browser.
void openInBrowser(String url) {
  if (!url.startsWith('https://') && !url.startsWith('http://')) return;
  Process.run('rundll32', ['url.dll,FileProtocolHandler', url]);
}

/// Library > Following: the artists the user follows.
class FollowingView extends ConsumerWidget {
  const FollowingView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final artists = ref.watch(followProvider);
    if (artists.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: const [
          PageHeader(title: 'Following'),
          Expanded(
            child: EmptyState(
              icon: LucideIcons.userPlus,
              title: 'Follow artists you love',
              message:
                  'Press Follow on an artist\'s page to see them here, with '
                  'their new releases.',
            ),
          ),
        ],
      );
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        PageHeader(
          title: 'Following',
          subtitle:
              '${artists.length} ${artists.length == 1 ? 'artist' : 'artists'}',
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Wrap(
            spacing: 8,
            runSpacing: 12,
            children: [
              for (final artist in artists) _ArtistTile(artist: artist),
            ],
          ),
        ),
      ],
    );
  }
}

class _ArtistTile extends ConsumerStatefulWidget {
  final ArtistSummary artist;
  const _ArtistTile({required this.artist});

  @override
  ConsumerState<_ArtistTile> createState() => _ArtistTileState();
}

class _ArtistTileState extends ConsumerState<_ArtistTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final artist = widget.artist;
    return Pressable(
      onHover: (hovered) => setState(() => _hovered = hovered),
      onPressed: () =>
          openArtist(ref, (deezerId: artist.deezerId, name: artist.name)),
      label: artist.name,
      builder: (context, _) => AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        width: 150,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: _hovered ? AppConstants.hover : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          children: [
            ClipOval(
              child: SizedBox(
                width: 128,
                height: 128,
                child: artist.pictureUrl == null
                    ? Container(color: AppConstants.surfaceRaised)
                    : CachedNetworkImage(
                        imageUrl: artist.pictureUrl!,
                        fit: BoxFit.cover,
                        errorWidget: (_, _, _) =>
                            Container(color: AppConstants.surfaceRaised),
                      ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              artist.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: AppFont.body,
                fontWeight: FontWeight.w600,
                color: AppConstants.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
