import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../application/appearance_controller.dart';
import '../core/constants/app_constants.dart';
import '../core/theme/kazuro_palette.dart';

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
        if (!mobile) ...[
          _Choice<bool>(
            title: 'Interface layout',
            description: value.legacyUi
                ? 'Classic ascent.music layout with left sidebar, rounded stage, and docked right pane.'
                : 'Modern Kazuro layout with centred top tabs and floating player bar.',
            value: value.legacyUi,
            options: const {
              false: 'Kazuro',
              true: 'Legacy',
            },
            onChanged: (next) =>
                controller.update(value.copyWith(legacyUi: next)),
          ),
          if (value.legacyUi) ...[
            gap(),
            _Choice<NavigationPosition>(
              title: 'Sidebar side',
              description: 'Choose which side the legacy navigation sidebar sits on.',
              value: value.navigationPosition,
              options: const {
                NavigationPosition.leading: 'Left',
                NavigationPosition.trailing: 'Right',
              },
              onChanged: (next) =>
                  controller.update(value.copyWith(navigationPosition: next)),
            ),
            gap(),
            _Choice<DockPosition>(
              title: 'Player bar position',
              description: 'Dock the legacy player bar at the bottom or top.',
              value: value.playerPosition,
              options: const {
                DockPosition.bottom: 'Bottom',
                DockPosition.top: 'Top',
              },
              onChanged: (next) =>
                  controller.update(value.copyWith(playerPosition: next)),
            ),
          ],
          gap(),
        ],
        _ColourSettings(value: value, controller: controller),
        gap(),
        _SliderSetting(
          title: 'Background glow',
          valueLabel: '${(value.glow * 100).round()}%',
          value: value.glow,
          min: 0,
          max: 1.5,
          divisions: 30,
          onChanged: (next) => controller.update(value.copyWith(glow: next)),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Glow in the song\'s colours'),
          subtitle: const Text(
            'The background takes its colours from the playing song\'s cover.',
          ),
          value: value.followSong,
          onChanged: (next) =>
              controller.update(value.copyWith(followSong: next)),
        ),
        gap(),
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

/// Colour themes plus the three colours anyone can pick by hand.
class _ColourSettings extends StatelessWidget {
  final AppearanceSettings value;
  final AppearanceController controller;

  const _ColourSettings({required this.value, required this.controller});

  @override
  Widget build(BuildContext context) {
    final current = value.palette;
    final isPreset = KazuroPalette.presets.any((p) => p.$2 == current);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _Heading(
          title: 'Colour theme',
          description:
              'Recolours the whole app: gradients, glows and the background.',
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 12,
          children: [
            for (final (name, palette) in KazuroPalette.presets)
              _ThemeSwatch(
                name: name,
                palette: palette,
                selected: palette == current,
                onTap: () => controller.update(value.withPalette(palette)),
              ),
            if (!isPreset)
              _ThemeSwatch(
                name: 'Custom',
                palette: current,
                selected: true,
                onTap: () {},
              ),
          ],
        ),
        const SizedBox(height: 18),
        const _Heading(
          title: 'Your own colours',
          description: 'Pick any colour for each part.',
        ),
        const SizedBox(height: 8),
        _ColourRow(
          label: 'Main colour',
          color: value.mainColor,
          onChanged: (c) => controller.update(value.copyWith(mainColor: c)),
        ),
        _ColourRow(
          label: 'Second colour',
          color: value.secondColor,
          onChanged: (c) => controller.update(value.copyWith(secondColor: c)),
        ),
        _ColourRow(
          label: 'Background',
          color: value.backgroundColor,
          darkOnly: true,
          onChanged: (c) =>
              controller.update(value.copyWith(backgroundColor: c)),
        ),
      ],
    );
  }
}

class _Heading extends StatelessWidget {
  final String title;
  final String description;

  const _Heading({required this.title, required this.description});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: AppFont.bodyLarge,
            fontWeight: FontWeight.w600,
            color: AppConstants.textPrimary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          description,
          style: TextStyle(
            fontSize: AppFont.caption,
            color: AppConstants.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _ThemeSwatch extends StatelessWidget {
  final String name;
  final KazuroPalette palette;
  final bool selected;
  final VoidCallback onTap;

  const _ThemeSwatch({
    required this.name,
    required this.palette,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: '$name colour theme',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: SizedBox(
          width: 76,
          child: Column(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: 64,
                height: 44,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: selected
                        ? AppConstants.textPrimary
                        : AppConstants.glassBorder,
                    width: 2,
                  ),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        palette.second,
                        palette.main,
                        palette.background,
                      ],
                      stops: const [0, 0.5, 1],
                    ),
                  ),
                  child: selected
                      ? const Icon(
                          LucideIcons.check,
                          size: 18,
                          color: Colors.white,
                        )
                      : null,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppFont.caption,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected
                      ? AppConstants.textPrimary
                      : AppConstants.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ColourRow extends StatelessWidget {
  final String label;
  final Color color;
  final bool darkOnly;
  final ValueChanged<Color> onChanged;

  const _ColourRow({
    required this.label,
    required this.color,
    required this.onChanged,
    this.darkOnly = false,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () async {
        final picked = await showDialog<Color>(
          context: context,
          builder: (_) => ColourPickerDialog(
            title: label,
            initial: color,
            darkOnly: darkOnly,
          ),
        );
        if (picked != null) onChanged(picked);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(
                  color: AppConstants.glassHighlight,
                  width: 2,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: AppFont.body,
                  fontWeight: FontWeight.w600,
                  color: AppConstants.textPrimary,
                ),
              ),
            ),
            Text(
              hexOf(color),
              style: TextStyle(
                fontSize: AppFont.caption,
                color: AppConstants.textSecondary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              LucideIcons.pipette,
              size: 16,
              color: AppConstants.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}

String hexOf(Color color) =>
    '#${(color.value & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

Color? colourFromHex(String text) {
  final hex = text.trim().replaceFirst('#', '');
  if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(hex)) return null;
  return Color(int.parse(hex, radix: 16) | 0xFF000000);
}

/// Picks any colour: hue, saturation and brightness sliders, a hex field and
/// a row of quick picks. Returns the colour, or null when cancelled.
class ColourPickerDialog extends StatefulWidget {
  final String title;
  final Color initial;

  /// Keep the brightness low, for backgrounds that white text sits on.
  final bool darkOnly;

  const ColourPickerDialog({
    super.key,
    required this.title,
    required this.initial,
    this.darkOnly = false,
  });

  @override
  State<ColourPickerDialog> createState() => _ColourPickerDialogState();
}

class _ColourPickerDialogState extends State<ColourPickerDialog> {
  late HSVColor _hsv;
  late final TextEditingController _hex;

  double get _maxValue => widget.darkOnly ? 0.22 : 1;

  static const _quick = [
    Color(0xFF2563EB),
    Color(0xFF0EA5E9),
    Color(0xFF06B6D4),
    Color(0xFF10B981),
    Color(0xFF84CC16),
    Color(0xFFEAB308),
    Color(0xFFF97316),
    Color(0xFFEF4444),
    Color(0xFFEC4899),
    Color(0xFFA855F7),
    Color(0xFF6366F1),
    Color(0xFF71717A),
  ];

  @override
  void initState() {
    super.initState();
    _hsv = _clamp(HSVColor.fromColor(widget.initial));
    _hex = TextEditingController(text: hexOf(_hsv.toColor()));
  }

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  HSVColor _clamp(HSVColor hsv) =>
      hsv.withValue(hsv.value.clamp(0.0, _maxValue));

  void _set(HSVColor next, {bool fromHex = false}) {
    setState(() => _hsv = _clamp(next));
    if (!fromHex) _hex.text = hexOf(_hsv.toColor());
  }

  @override
  Widget build(BuildContext context) {
    final colour = _hsv.toColor();
    final quick = widget.darkOnly
        ? [
            for (final c in _quick)
              HSVColor.fromColor(c)
                  .withValue(0.08)
                  .withSaturation(0.6)
                  .toColor(),
          ]
        : _quick;
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 340,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 64,
              decoration: BoxDecoration(
                color: colour,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppConstants.glassBorder),
              ),
            ),
            const SizedBox(height: 16),
            _GradientSlider(
              label: 'Hue',
              value: _hsv.hue / 360,
              colours: [
                for (var h = 0; h <= 360; h += 60)
                  HSVColor.fromAHSV(1, h.toDouble(), 1, 1).toColor(),
              ],
              onChanged: (v) => _set(_hsv.withHue(v * 360)),
            ),
            _GradientSlider(
              label: 'Colourfulness',
              value: _hsv.saturation,
              colours: [
                _hsv.withSaturation(0).toColor(),
                _hsv.withSaturation(1).toColor(),
              ],
              onChanged: (v) => _set(_hsv.withSaturation(v)),
            ),
            _GradientSlider(
              label: 'Brightness',
              value: _hsv.value / _maxValue,
              colours: [
                _hsv.withValue(0).toColor(),
                _hsv.withValue(_maxValue).toColor(),
              ],
              onChanged: (v) => _set(_hsv.withValue(v * _maxValue)),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in quick)
                  InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => _set(HSVColor.fromColor(c)),
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        color: c,
                        shape: BoxShape.circle,
                        border: Border.all(color: AppConstants.glassBorder),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _hex,
              decoration: const InputDecoration(
                labelText: 'Hex code',
                hintText: '#2563EB',
              ),
              onChanged: (text) {
                final parsed = colourFromHex(text);
                if (parsed != null) {
                  _set(HSVColor.fromColor(parsed), fromHex: true);
                }
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, colour),
          child: const Text('Use colour'),
        ),
      ],
    );
  }
}

class _GradientSlider extends StatelessWidget {
  final String label;
  final double value;
  final List<Color> colours;
  final ValueChanged<double> onChanged;

  const _GradientSlider({
    required this.label,
    required this.value,
    required this.colours,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: AppFont.caption,
              color: AppConstants.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              void pick(Offset local) =>
                  onChanged((local.dx / width).clamp(0.0, 1.0));
              return Semantics(
                slider: true,
                label: label,
                value: '${(value * 100).round()}%',
                child: GestureDetector(
                  onTapDown: (d) => pick(d.localPosition),
                  onHorizontalDragUpdate: (d) => pick(d.localPosition),
                  child: SizedBox(
                    height: 22,
                    child: Stack(
                      clipBehavior: Clip.none,
                      alignment: Alignment.centerLeft,
                      children: [
                        Container(
                          height: 14,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(999),
                            gradient: LinearGradient(colors: colours),
                            border: Border.all(color: AppConstants.glassBorder),
                          ),
                        ),
                        Positioned(
                          left: (value.clamp(0.0, 1.0) * width) - 11,
                          child: Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.white,
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x66000000),
                                  blurRadius: 6,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
