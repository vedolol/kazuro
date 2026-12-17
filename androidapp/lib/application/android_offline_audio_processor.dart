import 'dart:io';

import 'package:ffmpeg_kit_flutter_new_audio/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_audio/return_code.dart';
import 'package:flutter/foundation.dart';

/// Bakes a playback speed into an offline download using the bundled FFmpeg.
/// Keep pitch uses atempo; otherwise asetrate/aresample slows and lowers the
/// voice like a record.
Future<String?> processAndroidOfflineAudio({
  required String inputPath,
  required String outputPath,
  required double speed,
  required bool keepPitch,
}) async {
  final clamped = speed.clamp(0.5, 2.0);
  final filter = keepPitch
      ? 'atempo=${clamped.toStringAsFixed(4)}'
      : 'aresample=48000,asetrate=${(48000 * clamped).round()},aresample=48000';
  final command =
      '-hide_banner -loglevel error -y '
      '-i ${_quote(inputPath)} '
      '-af ${_quote(filter)} '
      '-vn -c:a libmp3lame -q:a 2 '
      '${_quote(outputPath)}';
  try {
    final session = await FFmpegKit.execute(command);
    final code = await session.getReturnCode();
    if (ReturnCode.isSuccess(code)) {
      final output = File(outputPath);
      if (await output.exists() && await output.length() > 1024) {
        return outputPath;
      }
    }
    debugPrint(
      '[Offline] ffmpeg speed change failed: ${await session.getLogsAsString()}',
    );
  } catch (error) {
    debugPrint('[Offline] ffmpeg speed change failed: $error');
  }
  return null;
}

String _quote(String value) => '"${value.replaceAll('"', r'\"')}"';
