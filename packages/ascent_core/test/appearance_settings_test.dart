import 'package:ascent_core/application/appearance_controller.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('appearance settings round-trip every customization', () {
    const settings = AppearanceSettings(
      material: SurfaceMaterial.frosted,
      blur: 27,
      surfaceOpacity: 0.61,
      cornerRadius: 19,
      artworkRadius: 11,
      density: InterfaceDensity.compact,
      playerPosition: DockPosition.top,
      navigationPosition: NavigationPosition.trailing,
      reduceMotion: true,
    );

    final restored = AppearanceSettings.fromJson(settings.toJson());

    expect(restored.material, SurfaceMaterial.frosted);
    expect(restored.blur, 27);
    expect(restored.surfaceOpacity, 0.61);
    expect(restored.cornerRadius, 19);
    expect(restored.artworkRadius, 11);
    expect(restored.density, InterfaceDensity.compact);
    expect(restored.playerPosition, DockPosition.top);
    expect(restored.navigationPosition, NavigationPosition.trailing);
    expect(restored.reduceMotion, isTrue);
  });

  test('invalid settings fall back or clamp to safe values', () {
    final settings = AppearanceSettings.fromJson({
      'material': 'unknown',
      'blur': 100,
      'surfaceOpacity': 0,
      'cornerRadius': -8,
      'artworkRadius': 80,
    });

    expect(settings.material, SurfaceMaterial.solid);
    expect(settings.blur, 40);
    expect(settings.surfaceOpacity, 0.35);
    expect(settings.cornerRadius, 0);
    expect(settings.artworkRadius, 20);
  });
}
