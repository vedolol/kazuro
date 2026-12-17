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

    final label = player.isRemote
        ? player.remoteDeviceName ?? 'Other device'
        : 'This PC';
    return Tooltip(
      message: 'Playing on $label',
      child: PopupMenuButton<String>(
        tooltip: '',
        offset: const Offset(0, -220),
        onSelected: (id) => ref
            .read(connectControllerProvider.notifier)
            .playOn(id == 'local' ? null : id),
        itemBuilder: (_) => [
          _item(
            value: 'local',
            icon: LucideIcons.monitor,
            name: 'This PC',
            detail: player.isRemote ? 'Available' : 'Playing here',
            selected: !player.isRemote,
          ),
          for (final device in connect.devices)
            _item(
              value: device.id,
              icon: device.platform == 'android'
                  ? LucideIcons.smartphone
                  : LucideIcons.monitor,
              name: device.name,
              detail: player.remoteDeviceId == device.id
                  ? 'Playing here'
                  : (connect.isPlaying(device.id)
                        ? 'Playing now'
                        : 'Available'),
              selected: player.remoteDeviceId == device.id,
            ),
        ],
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Icon(
            player.isRemote ? LucideIcons.cast : LucideIcons.monitorSpeaker,
            size: 17,
            color: player.isRemote
                ? AppConstants.textPrimary
                : AppConstants.textSecondary,
          ),
        ),
      ),
    );
  }

  PopupMenuItem<String> _item({
    required String value,
    required IconData icon,
    required String name,
    required String detail,
    required bool selected,
  }) {
    return PopupMenuItem(
      value: value,
      height: 52,
      child: Row(
        children: [
          Icon(icon, size: 18, color: AppConstants.textSecondary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
                Text(
                  detail,
                  style: const TextStyle(
                    fontSize: AppFont.small,
                    color: AppConstants.textTertiary,
                  ),
                ),
              ],
            ),
          ),
          if (selected)
            const Icon(
              LucideIcons.check,
              size: 17,
              color: AppConstants.textPrimary,
            ),
        ],
      ),
    );
  }
}
