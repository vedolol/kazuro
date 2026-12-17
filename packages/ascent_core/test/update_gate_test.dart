import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ascent_core/application/update_controller.dart';
import 'package:ascent_core/presentation/update_gate.dart';

class _Known extends UpdateController {
  _Known(AppUpdate? update) : super(autoCheck: false) {
    if (update != null) state = UpdateState(available: update);
  }
}

void main() {
  const update = AppUpdate(
    version: '2026.10.24-3',
    notes: '**Phone**\n- Songs start sooner\n- Downloads finish',
    url: 'https://example.com/ascent.music.apk',
  );

  Future<int Function()> pumpApp(
    WidgetTester tester,
    AppUpdate? available,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          updateControllerProvider.overrideWith((ref) => _Known(available)),
        ],
        child: MaterialApp(
          builder: (context, child) => UpdateGate(child: child!),
          home: Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => taps++,
                child: const Text('Play'),
              ),
            ),
          ),
        ),
      ),
    );
    return () => taps;
  }

  testWidgets('a new version covers the app until it is installed', (
    tester,
  ) async {
    final taps = await pumpApp(tester, update);
    expect(find.text('Update required'), findsOneWidget);
    expect(find.textContaining('2026.10.24-3 is out'), findsOneWidget);
    expect(find.text('•  Songs start sooner'), findsOneWidget);
    expect(find.text('Phone'), findsOneWidget);
    expect(find.text('Update now'), findsOneWidget);
    // No way around it: no close button, and the app underneath takes no taps
    expect(find.byIcon(Icons.close_rounded), findsNothing);
    await tester.tapAt(const Offset(5, 5));
    await tester.tap(find.text('Play'), warnIfMissed: false);
    expect(taps(), 0);
  });

  testWidgets('without an update the app is left alone', (tester) async {
    final taps = await pumpApp(tester, null);
    expect(find.text('Update required'), findsNothing);
    await tester.tap(find.text('Play'));
    expect(taps(), 1);
  });

  testWidgets('a small window (the PC mini player) gets a compact screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 320);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpApp(tester, update);
    expect(find.text('Update required'), findsOneWidget);
    expect(find.text('Version 2026.10.24-3 is out.'), findsOneWidget);
    expect(find.text('•  Songs start sooner'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
