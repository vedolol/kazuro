import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/constants/app_constants.dart';
import 'playback_speed_dialog.dart';
import 'ui.dart';

/// A small "1.5×" button that opens the speed slider and presets.
class PlaybackSpeedButton extends StatelessWidget {
  final double speed;
  final ValueChanged<double> onChanged;
  final bool compact;
  final bool? preservePitch;
  final ValueChanged<bool>? onPreservePitchChanged;

  const PlaybackSpeedButton({
    super.key,
    required this.speed,
    required this.onChanged,
    this.compact = false,
    this.preservePitch,
    this.onPreservePitchChanged,
  });

  String _label(double value) => value == value.roundToDouble()
      ? '${value.toInt()}×'
      : '${value.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '')}×';

  @override
  Widget build(BuildContext context) {
    final canTogglePitch =
        preservePitch != null && onPreservePitchChanged != null;
    return Tooltip(
      message: canTogglePitch && !preservePitch!
          ? 'Playback speed · pitch follows speed'
          : 'Playback speed',
      waitDuration: const Duration(milliseconds: 500),
      child: Pressable(
        onPressed: () => showPlaybackSpeedDialog(
          context,
          speed: speed,
          preservePitch: preservePitch,
          onSpeedChanged: onChanged,
          onPreservePitchChanged: onPreservePitchChanged,
        ),
        label: 'Playback speed ${_label(speed)}',
        radius: BorderRadius.circular(7),
        builder: (context, hovered) => Container(
          height: compact ? 28 : 34,
          padding: EdgeInsets.symmetric(horizontal: compact ? 7 : 10),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(hovered ? 0.14 : 0.08),
            borderRadius: BorderRadius.circular(7),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                LucideIcons.gauge,
                size: compact ? 12 : 15,
                color: AppConstants.textSecondary,
              ),
              SizedBox(width: compact ? 4 : 5),
              Text(
                _label(speed),
                style: TextStyle(
                  fontSize: compact ? AppFont.micro : AppFont.caption,
                  fontWeight: FontWeight.w600,
                  color: AppConstants.textPrimary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
