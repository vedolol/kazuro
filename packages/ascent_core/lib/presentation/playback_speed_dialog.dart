import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../core/constants/app_constants.dart';
import 'ui.dart';

/// Speed picker with a fine slider, presets, and the pitch mode.
Future<void> showPlaybackSpeedDialog(
  BuildContext context, {
  required double speed,
  bool? preservePitch,
  ValueChanged<double>? onSpeedChanged,
  ValueChanged<bool>? onPreservePitchChanged,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) => PlaybackSpeedDialog(
      speed: speed,
      preservePitch: preservePitch,
      onSpeedChanged: onSpeedChanged,
      onPreservePitchChanged: onPreservePitchChanged,
    ),
  );
}

class PlaybackSpeedDialog extends StatefulWidget {
  final double speed;
  final bool? preservePitch;
  final ValueChanged<double>? onSpeedChanged;
  final ValueChanged<bool>? onPreservePitchChanged;

  const PlaybackSpeedDialog({
    super.key,
    required this.speed,
    this.preservePitch,
    this.onSpeedChanged,
    this.onPreservePitchChanged,
  });

  @override
  State<PlaybackSpeedDialog> createState() => _PlaybackSpeedDialogState();
}

class _PlaybackSpeedDialogState extends State<PlaybackSpeedDialog> {
  static const _presets = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  late double _speed;
  late bool _preservePitch;

  @override
  void initState() {
    super.initState();
    _speed = widget.speed.clamp(0.5, 2.0);
    _preservePitch = widget.preservePitch ?? false;
  }

  String _label(double value) => value == value.roundToDouble()
      ? '${value.toInt()}×'
      : '${value.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '')}×';

  void _setSpeed(double value) {
    final clamped = value.clamp(0.5, 2.0);
    setState(() => _speed = clamped);
    widget.onSpeedChanged?.call(clamped);
  }

  @override
  Widget build(BuildContext context) {
    return AppearanceDialog(
      child: SizedBox(
        width: 390,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(
                    LucideIcons.gauge,
                    size: 19,
                    color: AppConstants.textSecondary,
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Playback speed',
                      style: TextStyle(
                        fontSize: AppFont.title,
                        fontWeight: FontWeight.w600,
                        color: AppConstants.textPrimary,
                      ),
                    ),
                  ),
                  Text(
                    _label(_speed),
                    style: const TextStyle(
                      fontSize: AppFont.body,
                      fontWeight: FontWeight.w600,
                      color: AppConstants.textPrimary,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconAction(
                    icon: LucideIcons.x,
                    size: 16,
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Slider(
                min: 0.5,
                max: 2.0,
                divisions: 30,
                value: _speed,
                label: _label(_speed),
                onChanged: _setSpeed,
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: const [
                  Text(
                    '0.5×',
                    style: TextStyle(
                      fontSize: AppFont.micro,
                      color: AppConstants.textTertiary,
                    ),
                  ),
                  Text(
                    '2×',
                    style: TextStyle(
                      fontSize: AppFont.micro,
                      color: AppConstants.textTertiary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final preset in _presets)
                    _SpeedChip(
                      label: _label(preset),
                      selected: (_speed - preset).abs() < 0.01,
                      onTap: () => _setSpeed(preset),
                    ),
                ],
              ),
              if (widget.preservePitch != null &&
                  widget.onPreservePitchChanged != null) ...[
                const SizedBox(height: 12),
                const Divider(color: AppConstants.border, height: 1),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Keep pitch',
                    style: TextStyle(
                      fontSize: AppFont.body,
                      color: AppConstants.textPrimary,
                    ),
                  ),
                  subtitle: const Text(
                    'Off lets slow songs get deeper instead of sounding robotic.',
                    style: TextStyle(
                      fontSize: AppFont.caption,
                      height: 1.35,
                      color: AppConstants.textSecondary,
                    ),
                  ),
                  value: _preservePitch,
                  onChanged: (value) {
                    setState(() => _preservePitch = value);
                    widget.onPreservePitchChanged?.call(value);
                  },
                ),
              ],
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: PillButton(
                  label: 'Done',
                  primary: true,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SpeedChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SpeedChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: selected
              ? Colors.white.withOpacity(0.14)
              : Colors.white.withOpacity(0.04),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? AppConstants.textSecondary : AppConstants.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: AppFont.caption,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected
                ? AppConstants.textPrimary
                : AppConstants.textSecondary,
          ),
        ),
      ),
    );
  }
}
