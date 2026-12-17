import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/discovery_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/presentation/ui.dart';

import 'artist_page.dart';
import '../shell_state.dart';

/// Library > Following: the artists the user follows.
class FollowingPage extends ConsumerWidget {
  const FollowingPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final artists = ref.watch(followProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Following'),
      ),
      body: artists.isEmpty
          ? const EmptyState(
              icon: LucideIcons.userPlus,
              title: 'Follow artists you love',
              message:
                  "Tap Follow on an artist's page to see them here, with "
                  'their new releases.',
            )
          : ListView(
              padding: EdgeInsets.only(bottom: bottomInset(context)),
              children: [
                SizedBox(
                  height: 150,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    itemCount: artists.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 14),
                    itemBuilder: (_, i) {
                      final a = artists[i];
                      return GestureDetector(
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => ArtistPage(
                              artist: (deezerId: a.deezerId, name: a.name),
                            ),
                          ),
                        ),
                        child: SizedBox(
                          width: 104,
                          child: Column(
                            children: [
                              ClipOval(
                                child: SizedBox(
                                  width: 100,
                                  height: 100,
                                  child: a.pictureUrl == null
                                      ? Container(
                                          color: AppConstants.surfaceRaised,
                                        )
                                      : CachedNetworkImage(
                                          imageUrl: a.pictureUrl!,
                                          fit: BoxFit.cover,
                                        ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                a.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: AppFont.caption,
                                  fontWeight: FontWeight.w600,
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
