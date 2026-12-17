import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../application/audio_player_controller.dart';
import '../application/sync_controller.dart';
import '../core/constants/app_constants.dart';

/// Sessions the user closed the banner for (by device and time).
final _dismissedSessionsProvider = StateProvider<Set<String>>((ref) => {});

/// Offers to carry on with what another of the user's devices played last,
/// when that is newer than anything played here and nothing plays now.
class ContinueBanner extends ConsumerWidget {
  const ContinueBanner({super.key});

  static String _id(DeviceSession s) =>
      '${s.deviceId}@${s.at.millisecondsSinceEpoch}';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(syncControllerProvider);
    final playing = ref.watch(
      audioPlayerProvider.select(
        (p) => p.isPlaying || p.isBuffering || p.isRemote,
      ),
    );
    final dismissed = ref.watch(_dismissedSessionsProvider);
    if (playing || sync.sessions.isEmpty) return const SizedBox.shrink();

    final player = ref.read(audioPlayerProvider.notifier);
    final here = player.sessionUpdatedAt;
    final session = sync.sessions
        .where(
          (s) =>
              s.at.isAfter(here.add(const Duration(minutes: 1))) &&
              DateTime.now().difference(s.at) < const Duration(hours: 24) &&
              !dismissed.contains(_id(s)) &&
              // A device that's open shows up in the device list instead
              !sync.devices.any((d) => d.id == s.deviceId),
        )
        .firstOrNull;
    if (session == null) return const SizedBox.shrink();

    return Material(
      color: AppConstants.surfaceRaised,
      child: InkWell(
        onTap: () => player.continueSession(session.snapshot),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
          child: Row(
            children: [
              Icon(
                session.platform == 'android'
                    ? Icons.smartphone_rounded
                    : Icons.computer_rounded,
                size: 18,
                color: AppConstants.textSecondary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Continue "${session.track.title}" from ${session.deviceName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppConstants.textPrimary,
                    fontSize: AppFont.caption,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => player.continueSession(session.snapshot),
                child: const Text(
                  'Play',
                  style: TextStyle(color: AppConstants.textPrimary),
                ),
              ),
              IconButton(
                tooltip: 'Not now',
                onPressed: () =>
                    ref.read(_dismissedSessionsProvider.notifier).state = {
                      ...dismissed,
                      _id(session),
                    },
                icon: const Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: AppConstants.textTertiary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
