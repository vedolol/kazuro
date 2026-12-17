import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/application/connect_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';

/// Output picker shown only while another linked app is open.
class DevicePickerButton extends ConsumerWidget {
  const DevicePickerButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final connect = ref.watch(connectControllerProvider);
    final player = ref.watch(audioPlayerProvider);
    if (connect.devices.isEmpty && !player.isRemote) {
      return const SizedBox.shrink();
    }

    return IconButton(
      icon: Icon(
        player.isRemote ? LucideIcons.cast : LucideIcons.monitorSpeaker,
        size: 22,
        color: player.isRemote
            ? AppConstants.textPrimary
            : AppConstants.textSecondary,
      ),
      tooltip: 'Choose where music plays',
      onPressed: () => _show(context),
    );
  }

  void _show(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => const _DeviceSheet(),
    );
  }
}

class _DeviceSheet extends ConsumerWidget {
  const _DeviceSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final connect = ref.watch(connectControllerProvider);
    final player = ref.watch(audioPlayerProvider);

    Widget tile({
      required String? id,
      required String name,
      required IconData icon,
      required String detail,
    }) {
      final selected =
          id == player.remoteDeviceId || (id == null && !player.isRemote);
      return ListTile(
        minTileHeight: 56,
        leading: Icon(
          icon,
          color: selected
              ? AppConstants.textPrimary
              : AppConstants.textSecondary,
        ),
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(detail),
        trailing: selected
            ? const Icon(LucideIcons.check, color: AppConstants.textPrimary)
            : null,
        onTap: () {
          Navigator.of(context).pop();
          ref.read(connectControllerProvider.notifier).playOn(id);
        },
      );
    }

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                'Play on',
                style: TextStyle(
                  fontSize: AppFont.heading,
                  fontWeight: FontWeight.w700,
                  color: AppConstants.textPrimary,
                ),
              ),
            ),
            tile(
              id: null,
              name: 'This phone',
              icon: LucideIcons.smartphone,
              detail: player.isRemote ? 'Available' : 'Playing here',
            ),
            for (final device in connect.devices)
              tile(
                id: device.id,
                name: device.name,
                icon: device.platform == 'android'
                    ? LucideIcons.smartphone
                    : LucideIcons.monitor,
                detail: player.remoteDeviceId == device.id
                    ? 'Playing here'
                    : (connect.isPlaying(device.id)
                          ? 'Playing now'
                          : 'Available'),
              ),
          ],
        ),
      ),
    );
  }
}
