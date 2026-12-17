import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:ascent_music/main.dart';

void main() {
  setUpAll(() {
    final dllFile = ['Debug', 'Release', 'Profile']
        .map((c) => File('build/windows/x64/runner/$c/libmpv-2.dll'))
        .firstWhere((f) => f.existsSync(), orElse: () => File('libmpv-2.dll'));
    if (dllFile.existsSync()) {
      MediaKit.ensureInitialized(libmpv: dllFile.absolute.path);
    }
  });

  testWidgets('ascent.music desktop layout smoke test', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    await tester.pumpWidget(const ProviderScope(child: AscentMusicApp()));
    expect(find.byType(AscentMusicApp), findsOneWidget);
  });
}
