import 'package:flutter/services.dart';

/// Pushes the current song into the Android home-screen widget.
class HomeWidgetBridge {
  static const _channel = MethodChannel('ascent/widget');

  static Future<void> update({
    required String title,
    required String artist,
    required bool playing,
    String? artUrl,
  }) async {
    try {
      await _channel.invokeMethod('update', {
        'title': title,
        'artist': artist,
        'playing': playing,
        'artUrl': artUrl,
      });
    } catch (_) {}
  }

  static Future<void> clear() async {
    try {
      await _channel.invokeMethod('clear');
    } catch (_) {}
  }
}
