import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum VoiceStatus {
  off,
  starting,
  listening,
  noMicrophone,
  noRecognizer,
  blocked,
  error,
}

/// A microphone or speech recognizer installed on this PC.
typedef VoiceOption = ({String id, String name});

/// Listens for phrases with Windows' own offline speech recognizer (see
/// windows/runner/voice_listener.h). Nothing is recorded or sent anywhere.
class VoiceRecognizer {
  VoiceRecognizer() {
    if (Platform.isWindows) _channel.setMethodCallHandler(_onCall);
  }

  static const _channel = MethodChannel('ascent/voice');

  void Function(VoiceStatus status, bool echoCancelled)? onStatus;

  /// A phrase (by id) was heard, with how sure the recognizer is (0..1).
  void Function(String id, double confidence)? onHeard;

  /// The recognizer can't listen for the phrase with this id.
  void Function(String id)? onBadPhrase;

  /// How loud the microphone is (0..1), while [setLevels] is on.
  final level = ValueNotifier<double>(0);

  Future<void> _onCall(MethodCall call) async {
    final args = call.arguments as Map;
    final text = args['text'] as String;
    final value = (args['value'] as num).toDouble();
    switch (call.method) {
      case 'status':
        final status = VoiceStatus.values.asNameMap()[text];
        if (status == null) return;
        if (status != VoiceStatus.listening) level.value = 0;
        onStatus?.call(status, args['echoCancelled'] == true);
      case 'heard':
        onHeard?.call(text, value);
      case 'badPhrase':
        onBadPhrase?.call(text);
      case 'level':
        level.value = value;
    }
  }

  /// Starts listening, or starts over with other phrases or settings.
  /// Phrases go by id. An empty [microphone] or [recognizer] means the
  /// Windows default.
  Future<void> start(
    Map<String, String> phrases, {
    String microphone = '',
    String recognizer = '',
  }) => _invoke('start', {
    'phrases': [
      for (final MapEntry(:key, :value) in phrases.entries)
        {'id': key, 'text': value},
    ],
    'microphone': microphone,
    'recognizer': recognizer,
  });

  Future<void> stop() => _invoke('stop');

  Future<void> setLevels(bool on) => _invoke('levels', on);

  Future<({List<VoiceOption> microphones, List<VoiceOption> recognizers})>
  options() async {
    final result = await _invoke('options');
    List<VoiceOption> read(String key) => [
      if (result is Map)
        for (final item in (result[key] as List? ?? const []))
          (id: item['id'] as String, name: item['name'] as String),
    ];
    return (microphones: read('microphones'), recognizers: read('recognizers'));
  }

  Future<Object?> _invoke(String method, [Object? arguments]) async {
    if (!Platform.isWindows) return null;
    try {
      return await _channel.invokeMethod<Object?>(method, arguments);
    } on MissingPluginException {
      return null; // tests
    } catch (e) {
      debugPrint('[VoiceRecognizer] $method failed: $e');
      return null;
    }
  }
}
