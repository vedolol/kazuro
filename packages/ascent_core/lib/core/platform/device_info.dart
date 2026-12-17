import 'dart:io';

import 'package:flutter/services.dart';

/// This device's name and, on phones, its media volume (which is what a
/// controlling PC adjusts; the app itself always plays at full volume there).
class DeviceInfo {
  static const _channel = MethodChannel('ascent/device');

  static ({String name, String platform})? _local;

  static Future<({String name, String platform})> local() async {
    if (_local != null) return _local!;
    if (Platform.isAndroid) {
      String? name;
      try {
        name = await _channel.invokeMethod<String>('name');
      } catch (_) {}
      return _local = (
        name: (name == null || name.trim().isEmpty) ? 'Phone' : name.trim(),
        platform: 'android',
      );
    }
    final host = Platform.localHostname.trim();
    return _local = (
      name: host.isEmpty ? 'PC' : host,
      platform: Platform.operatingSystem,
    );
  }

  /// The phone's media volume, 0 to 1 (null where there's none to control).
  static Future<double?> mediaVolume() async {
    if (!Platform.isAndroid) return null;
    try {
      return (await _channel.invokeMethod<num>('getVolume'))?.toDouble();
    } catch (_) {
      return null;
    }
  }

  static Future<void> setMediaVolume(double volume) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod('setVolume', {
        'volume': volume.clamp(0.0, 1.0),
      });
    } catch (_) {}
  }

  /// Calls [onChange] when the phone's media volume changes (volume buttons).
  static void listenMediaVolume(void Function(double volume) onChange) {
    if (!Platform.isAndroid) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'volumeChanged' && call.arguments is num)
        onChange((call.arguments as num).toDouble());
    });
  }
}
