import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/presentation/ui.dart';

typedef DownloadSpeedChoice = ({double speed, bool keepPitch});

Future<DownloadSpeedChoice?> showDownloadSpeedSheet(
  BuildContext context, {
  required String title,
  double initialSpeed = 1.0,
  bool initialKeepPitch = false,
}) {
  return showModalBottomSheet<DownloadSpeedChoice>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _DownloadSpeedSheet(
      title: title,
      initialSpeed: initialSpeed,
      initialKeepPitch: initialKeepPitch,
    ),
  );
}

class _DownloadSpeedSheet extends StatefulWidget {
  final String title;
  final double initialSpeed;
  final bool initialKeepPitch;

  const _DownloadSpeedSheet({
    required this.title,
    required this.initialSpeed,
    required this.initialKeepPitch,
  });

  @override
  State<_DownloadSpeedSheet> createState() => _DownloadSpeedSheetState();
}

class _DownloadSpeedSheetState extends State<_DownloadSpeedSheet> {
  static const _presets = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

  late double _speed;
  late bool _keepPitch;

  @override
  void initState() {
    super.initState();
    _speed = widget.initialSpeed.clamp(0.5, 2.0);
    _keepPitch = widget.initialKeepPitch;
  }

  String _label(double value) => value == value.roundToDouble()
      ? '${value.toInt()}×'
      : '${value.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '')}×';

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppConstants.surfaceRaised,
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(
                    LucideIcons.gauge,
                    size: 20,
                    color: AppConstants.textSecondary,
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Download at speed',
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
                      fontSize: AppFont.bodyLarge,
                      fontWeight: FontWeight.w600,
                      color: AppConstants.textPrimary,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: AppFont.caption,
                  color: AppConstants.textSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Slider(
                min: 0.5,
                max: 2.0,
                divisions: 30,
                value: _speed,
                label: _label(_speed),
                onChanged: (value) =>
                    setState(() => _speed = value.clamp(0.5, 2.0)),
              ),
              const Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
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
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final preset in _presets)
                    _SpeedChip(
                      label: _label(preset),
                      selected: (_speed - preset).abs() < 0.01,
                      onTap: () => setState(() => _speed = preset),
                    ),
                ],
              ),
              const SizedBox(height: 8),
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
                  'Off makes a slowed copy deeper instead of robotic.',
                  style: TextStyle(
                    fontSize: AppFont.caption,
                    color: AppConstants.textSecondary,
                  ),
                ),
                value: _keepPitch,
                onChanged: (value) => setState(() => _keepPitch = value),
              ),
              const SizedBox(height: 2),
              const Text(
                'Saved as MP3 for offline listening. The original file is not changed.',
                style: TextStyle(
                  fontSize: AppFont.small,
                  height: 1.35,
                  color: AppConstants.textTertiary,
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: PillButton(
                      label: 'Cancel',
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: PillButton(
                      label: 'Download',
                      icon: LucideIcons.download,
                      primary: true,
                      onPressed: () => Navigator.of(context)
                          .pop<DownloadSpeedChoice>((
                            speed: _speed,
                            keepPitch: _keepPitch,
                          )),
                    ),
                  ),
                ],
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
