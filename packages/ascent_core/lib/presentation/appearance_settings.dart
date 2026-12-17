import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../application/appearance_controller.dart';
import '../core/constants/app_constants.dart';

/// Shared appearance controls. Both apps use the same saved and synced profile.
class AppearanceSettingsPanel extends ConsumerWidget {
  final bool mobile;

  const AppearanceSettingsPanel({super.key, this.mobile = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(appearanceSettingsProvider);
    final controller = ref.read(appearanceSettingsProvider.notifier);

    Widget gap() => const SizedBox(height: 18);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Choice<SurfaceMaterial>(
          title: 'Surface style',
          description: value.isFrosted
              ? 'Translucent panels blur whatever moves behind them.'
              : 'Opaque panels keep the interface crisp and efficient.',
          value: value.material,
          options: const {
            SurfaceMaterial.solid: 'Solid',
            SurfaceMaterial.frosted: 'Frosted glass',
          },
          onChanged: (next) =>
              controller.update(value.copyWith(material: next)),
        ),
        if (value.isFrosted) ...[
          gap(),
          _SliderSetting(
            title: 'Glass blur',
            valueLabel: '${value.blur.round()} px',
            value: value.blur,
            min: 0,
            max: 40,
            divisions: 40,
            onChanged: (next) => controller.update(value.copyWith(blur: next)),
          ),
          gap(),
          _SliderSetting(
            title: 'Glass opacity',
            valueLabel: '${(value.surfaceOpacity * 100).round()}%',
            value: value.surfaceOpacity,
            min: 0.35,
            max: 1,
            divisions: 65,
            onChanged: (next) =>
                controller.update(value.copyWith(surfaceOpacity: next)),
          ),
        ],
        gap(),
        _SliderSetting(
          title: 'Corner rounding',
          valueLabel: '${value.cornerRadius.round()} px',
          value: value.cornerRadius,
          min: 0,
          max: 28,
          divisions: 28,
          onChanged: (next) =>
              controller.update(value.copyWith(cornerRadius: next)),
        ),
        gap(),
        _SliderSetting(
          title: 'Artwork rounding',
          valueLabel: '${value.artworkRadius.round()} px',
          value: value.artworkRadius,
          min: 0,
          max: 20,
          divisions: 20,
          onChanged: (next) =>
              controller.update(value.copyWith(artworkRadius: next)),
        ),
        gap(),
        _Choice<InterfaceDensity>(
          title: 'Interface spacing',
          description: 'Changes the size and spacing of controls and rows.',
          value: value.density,
          options: const {
            InterfaceDensity.compact: 'Compact',
            InterfaceDensity.comfortable: 'Comfortable',
            InterfaceDensity.spacious: 'Spacious',
          },
          onChanged: (next) => controller.update(value.copyWith(density: next)),
        ),
        gap(),
        _Choice<DockPosition>(
          title: 'Player position',
          description: 'Dock playback controls at the top or bottom.',
          value: value.playerPosition,
          options: const {
            DockPosition.top: 'Top',
            DockPosition.bottom: 'Bottom',
          },
          onChanged: (next) =>
              controller.update(value.copyWith(playerPosition: next)),
        ),
        gap(),
        _Choice<NavigationPosition>(
          title: mobile ? 'Navigation order' : 'Sidebar position',
          description: mobile
              ? 'Put navigation before or after the mini player.'
              : 'Move the library navigation to either side of the window.',
          value: value.navigationPosition,
          options: {
            NavigationPosition.leading: mobile ? 'Before player' : 'Left',
            NavigationPosition.trailing: mobile ? 'After player' : 'Right',
          },
          onChanged: (next) =>
              controller.update(value.copyWith(navigationPosition: next)),
        ),
        gap(),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Reduce motion'),
          subtitle: const Text('Removes non-essential interface animation.'),
          value: value.reduceMotion,
          onChanged: (next) =>
              controller.update(value.copyWith(reduceMotion: next)),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            icon: const Icon(LucideIcons.rotateCcw, size: 17),
            label: const Text('Restore appearance defaults'),
            onPressed: controller.reset,
          ),
        ),
      ],
    );
  }
}

class _Choice<T> extends StatelessWidget {
  final String title;
  final String description;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  const _Choice({
    required this.title,
    required this.description,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: AppFont.bodyLarge,
            fontWeight: FontWeight.w600,
            color: AppConstants.textPrimary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          description,
          style: const TextStyle(
            fontSize: AppFont.caption,
            color: AppConstants.textSecondary,
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final option in options.entries)
              ChoiceChip(
                label: Text(option.value),
                selected: option.key == value,
                showCheckmark: false,
                onSelected: (_) => onChanged(option.key),
              ),
          ],
        ),
      ],
    );
  }
}

class _SliderSetting extends StatelessWidget {
  final String title;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;

  const _SliderSetting({
    required this.title,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: AppFont.bodyLarge,
                  fontWeight: FontWeight.w600,
                  color: AppConstants.textPrimary,
                ),
              ),
            ),
            Text(
              valueLabel,
              style: const TextStyle(
                fontSize: AppFont.caption,
                color: AppConstants.textSecondary,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          label: valueLabel,
          onChanged: onChanged,
        ),
      ],
    );
  }
}
