import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/presentation/ui.dart';

/// Moon button in the player bar: pause after a while or at the end of the
/// song (fading out). Shows the time left while it's set.
class SleepTimerButton extends ConsumerStatefulWidget {
  const SleepTimerButton({super.key});

  @override
  ConsumerState<SleepTimerButton> createState() => _SleepTimerButtonState();
}

class _SleepTimerButtonState extends ConsumerState<SleepTimerButton> {
  Timer? _clock;

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  static String _left(Duration d) {
    if (d.inHours > 0) {
      return '${d.inHours}:${(d.inMinutes % 60).toString().padLeft(2, '0')}';
    }
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '${d.inMinutes}:$s';
  }

  Future<void> _openMenu(BuildContext buttonContext) async {
    final box = buttonContext.findRenderObject() as RenderBox;
    final origin = box.localToGlobal(Offset.zero);
    final player = ref.read(audioPlayerProvider);
    final choice = await showMenu<Object>(
      context: context,
      position: RelativeRect.fromLTRB(
        origin.dx,
        origin.dy - 8,
        origin.dx + box.size.width,
        origin.dy,
      ),
      items: [
        const PopupMenuItem(
          enabled: false,
          height: 30,
          child: Text(
            'Sleep timer',
            style: TextStyle(
              fontSize: AppFont.small,
              color: AppConstants.textTertiary,
            ),
          ),
        ),
        for (final minutes in const [5, 15, 30, 45, 60, 90])
          PopupMenuItem(
            value: Duration(minutes: minutes),
            height: 34,
            child: Text(
              minutes < 60
                  ? '$minutes minutes'
                  : '${minutes ~/ 60}${minutes % 60 == 0 ? '' : '.5'} hour${minutes > 60 ? 's' : ''}',
            ),
          ),
        const PopupMenuItem(
          value: 'track',
          height: 34,
          child: Text('End of this song'),
        ),
        if (player.sleepTimerOn) ...[
          const PopupMenuDivider(height: 9),
          const PopupMenuItem(
            value: 'off',
            height: 34,
            child: Text('Turn off'),
          ),
        ],
      ],
    );
    final controller = ref.read(audioPlayerProvider.notifier);
    if (choice is Duration) controller.setSleepTimer(choice);
    if (choice == 'track') controller.setSleepTimer(null, endOfTrack: true);
    if (choice == 'off') controller.setSleepTimer(null);
  }

  @override
  Widget build(BuildContext context) {
    final sleepAt = ref.watch(audioPlayerProvider.select((p) => p.sleepAt));
    final afterTrack = ref.watch(
      audioPlayerProvider.select((p) => p.sleepAfterTrack),
    );
    // Tick once a second only while a countdown shows
    if (sleepAt != null && _clock == null) {
      _clock = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (sleepAt == null && _clock != null) {
      _clock!.cancel();
      _clock = null;
    }
    final on = sleepAt != null || afterTrack;
    final left = sleepAt?.difference(DateTime.now());

    return Builder(
      builder: (buttonContext) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconAction(
            icon: on ? LucideIcons.moonStar : LucideIcons.moon,
            size: 16,
            active: on,
            tooltip: on
                ? (afterTrack
                      ? 'Pausing at the end of this song'
                      : 'Pausing in ${_left(left ?? Duration.zero)}')
                : 'Sleep timer',
            onPressed: () => _openMenu(buttonContext),
          ),
          if (left != null && !left.isNegative)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Text(
                _left(left),
                style: const TextStyle(
                  fontSize: AppFont.small,
                  fontFeatures: [FontFeature.tabularFigures()],
                  color: AppConstants.textSecondary,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
