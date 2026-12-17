import 'dart:io';
import 'package:ascent_music/presentation/app_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() {
    // Tests run on the desktop; borrow libmpv from the Windows app's build
    final dll = ['Release', 'Debug', 'Profile']
        .map((c) => File('../windowsapp/build/windows/x64/runner/$c/libmpv-2.dll'))
        .firstWhere((f) => f.existsSync(), orElse: () => File('libmpv-2.dll'));
    MediaKit.ensureInitialized(libmpv: dll.absolute.path);
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('shell shows the tabs and switches between them', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(const ProviderScope(child: MaterialApp(home: AppShell())));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Search'), findsOneWidget);
    expect(find.text('Library'), findsWidgets);

    await tester.tap(find.text('Library').last);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Liked songs'), findsOneWidget);
    expect(find.text('Local files'), findsOneWidget);

    await tester.tap(find.text('Liked songs'));
    await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
    expect(find.text('Songs you like will appear here'), findsOneWidget);
    // The bottom navigation stays while inside a tab
    expect(find.text('Home'), findsOneWidget);

    await tester.tap(find.text('Search'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Search for music'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
