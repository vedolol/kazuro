import 'dart:io';

import 'package:ascent_music/core/platform/link_launch.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const port = 47899; // not the app's port, so a running copy is never involved

  tearDown(LinkLaunch.stopListening);

  test('a second launch hands its link to the running copy', () async {
    final received = <String?>[];
    await LinkLaunch.listen(received.add, port: port);

    expect(
      await LinkLaunch.handOffToRunningInstance(
        'ascentmusic://play/D9hU',
        port: port,
      ),
      isTrue,
    );
    expect(await LinkLaunch.handOffToRunningInstance(null, port: port), isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(received, ['ascentmusic://play/D9hU', null]);
  });

  test('nothing running means this copy starts normally', () async {
    expect(
      await LinkLaunch.handOffToRunningInstance(
        'ascentmusic://play/D9hU',
        port: port,
      ),
      isFalse,
    );
  });

  test('other programs connecting are ignored', () async {
    final received = <String?>[];
    await LinkLaunch.listen(received.add, port: port);
    final s = await Socket.connect(InternetAddress.loopbackIPv4, port);
    s.write('GET / HTTP/1.1\r\nHost: x\r\n\r\n');
    await s.flush();
    await s.drain<void>().timeout(const Duration(seconds: 1), onTimeout: () {});
    s.destroy();
    expect(received, isEmpty);
  });
}
