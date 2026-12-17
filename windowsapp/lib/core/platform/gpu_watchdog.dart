import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

/// Notices when the graphics driver has reset under the app.
///
/// Flutter on Windows can't rebuild its GPU context, so after a driver
/// reset (e.g. AMD's "driver timeout") the window never updates again.
/// Once that has happened, even rendering a 1x1 picture fails.
class GpuWatchdog {
  static Timer? _timer;

  static void start(
    Future<void> Function() onLost, {
    Duration every = const Duration(seconds: 3),
  }) {
    _timer?.cancel();
    var failures = 0;
    var checking = false;
    _timer = Timer.periodic(every, (timer) async {
      if (checking) return;
      checking = true;
      final ok = await canRender();
      checking = false;
      // Twice in a row, so a one-off hiccup doesn't restart the app
      failures = ok ? 0 : failures + 1;
      if (failures >= 2 && timer.isActive) {
        timer.cancel();
        await onLost();
      }
    });
  }

  static void stop() {
    _timer?.cancel();
    _timer = null;
  }

  /// Whether the GPU can still draw (a tiny offscreen render).
  static Future<bool> canRender() async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder)
        .drawRect(const ui.Rect.fromLTWH(0, 0, 1, 1), ui.Paint());
    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(1, 1);
      image.dispose();
      return true;
    } catch (e) {
      debugPrint('[GpuWatchdog] Test render failed: $e');
      return false;
    } finally {
      picture.dispose();
    }
  }
}
