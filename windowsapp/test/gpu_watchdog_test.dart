import 'package:ascent_music/core/platform/gpu_watchdog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('a working GPU passes the check, so the app is not restarted', (
    tester,
  ) async {
    final ok = await tester.runAsync(GpuWatchdog.canRender);
    expect(ok, isTrue);

    var restarted = false;
    await tester.runAsync(() async {
      GpuWatchdog.start(
        () async => restarted = true,
        every: const Duration(milliseconds: 50),
      );
      await Future<void>.delayed(const Duration(milliseconds: 400));
      GpuWatchdog.stop();
    });
    expect(restarted, isFalse);
  });
}
