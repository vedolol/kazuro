import 'dart:io';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/data/datasources/audio_analysis_service.dart';
import 'package:ascent_core/data/datasources/ffmpeg_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';

// Runs the real libmpv from the Windows build on a generated clip (6 s tone
// then 6 s silence). Needs a prior `flutter build windows` and the clip in
// ASCENT_TEST_CLIP; skipped otherwise.
// ignore_for_file: avoid_print
void main() {
  final clip = Platform.environment['ASCENT_TEST_CLIP'];
  final libmpv =
      '${Directory.current.path}/build/windows/x64/runner/Release/libmpv-2.dll';

  test(
    'filters load in mpv and silence at the end is reported',
    () async {
      MediaKit.ensureInitialized(libmpv: libmpv);
      final player = Player();
      final native = player.platform as NativePlayer;
      await native.setProperty('volume', '0');
      final chain = AudioPlayerController.audioFilterChain(
        gains: const [6, 6, 4, 2, 0, 0, 0, 0, -1, -1],
        bassBoost: 3,
      );
      final errors = <String>[];
      player.stream.error.listen(errors.add);
      await native.setProperty('af', chain.join(','));
      await player.open(Media(clip!));
      await Future<void>.delayed(const Duration(seconds: 1));
      final af = await native.getProperty('af');
      print('af: $af errors: $errors');
      expect(errors, isEmpty);
      expect(af, contains('equalizer'));

      // Silence and loudness come from ffmpeg instead
      final analysis = await AudioAnalysisService(FfmpegService()).analyze(
        'clip',
        clip,
        const Duration(milliseconds: 39500),
        silence: true,
        loudness: true,
      );
      print('analysis: $analysis');
      expect(
        analysis?.trailingSilenceStart?.inMilliseconds,
        inInclusiveRange(31300, 31800),
      );
      expect(
        analysis?.leadingSilenceEnd?.inMilliseconds,
        inInclusiveRange(1300, 1700),
      );
      expect(analysis?.loudness, isNotNull);
      await player.dispose();
    },
    skip: clip == null ? 'set ASCENT_TEST_CLIP' : false,
    timeout: const Timeout(Duration(seconds: 40)),
  );
}
