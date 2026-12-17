import 'dart:convert';
import 'dart:io';

import 'package:ascent_music/core/platform/safe_preferences_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

void main() {
  late Directory dir;
  late File file;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('prefs_test');
    file = File('${dir.path}/shared_preferences.json');
  });
  tearDown(() => dir.delete(recursive: true));

  Future<SharedPreferences> openPrefs() async {
    SharedPreferencesStorePlatform.instance = await SafePreferencesStore.open(
      file,
    );
    SharedPreferences.resetStatic();
    return SharedPreferences.getInstance();
  }

  test('reads the stock plugin file and keeps a backup on save', () async {
    await file.writeAsString(jsonEncode({'flutter.liked_tracks': '[1,2]'}));
    final prefs = await openPrefs();
    expect(prefs.getString('liked_tracks'), '[1,2]');

    await prefs.setString('playlists', '[3]');
    final saved = jsonDecode(await file.readAsString()) as Map;
    expect(saved['flutter.liked_tracks'], '[1,2]');
    expect(saved['flutter.playlists'], '[3]');
    expect(File('${file.path}.bak').existsSync(), isTrue);
    expect(File('${file.path}.tmp').existsSync(), isFalse);
  });

  test('a zero-filled file after a crash falls back to the backup', () async {
    final prefs = await openPrefs();
    await prefs.setString('liked_tracks', '[old]');
    await prefs.setString('liked_tracks', '[new]');
    // What NTFS leaves after a hard reset mid-write
    await file.writeAsBytes(List.filled(5000, 0));

    final reopened = await openPrefs();
    expect(reopened.getString('liked_tracks'), '[old]');
    expect(File('${file.path}.damaged').existsSync(), isTrue);
    // The good copy is the main file again
    expect(jsonDecode(await file.readAsString()), isA<Map>());
  });

  test('a finished temp file wins when the rename was cut short', () async {
    final prefs = await openPrefs();
    await prefs.setString('k', 'a');
    await file.rename('${file.path}.bak');
    await File(
      '${file.path}.tmp',
    ).writeAsString(jsonEncode({'flutter.k': 'b'}));

    final reopened = await openPrefs();
    expect(reopened.getString('k'), 'b');
  });

  test('nothing readable starts empty instead of failing', () async {
    await file.writeAsBytes(List.filled(100, 0));
    final prefs = await openPrefs();
    expect(prefs.getKeys(), isEmpty);
    await prefs.setBool('x', true);
    expect((jsonDecode(await file.readAsString()) as Map)['flutter.x'], true);
  });

  test('rapid writes all land', () async {
    final prefs = await openPrefs();
    await Future.wait([
      for (var i = 0; i < 50; i++) prefs.setInt('n$i', i),
    ]);
    final saved = jsonDecode(await file.readAsString()) as Map;
    for (var i = 0; i < 50; i++) {
      expect(saved['flutter.n$i'], i);
    }
  });
}
