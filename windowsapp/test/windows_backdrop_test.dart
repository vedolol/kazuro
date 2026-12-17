import 'package:flutter_test/flutter_test.dart';
import 'package:ascent_music/core/platform/windows_backdrop.dart';

void main() {
  test('acrylic tint follows opacity and keeps a dark neutral color', () {
    expect(acrylicTint(0.35), 0x380A0808);
    expect(acrylicTint(1), 0xA00A0808);
    expect(acrylicTint(-1), acrylicTint(0.35));
    expect(acrylicTint(2), acrylicTint(1));
  });
}
