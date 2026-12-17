// Live end-to-end test of the sync engine against the deployed sync service.
// Run explicitly: flutter test test/sync_live_test.dart --tags live
@Tags(['live'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:ascent_core/application/library_controller.dart';
import 'package:ascent_core/application/sync_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/domain/models/music_track.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

MusicTrack _t(String id, String title) => MusicTrack(
  id: id,
  title: title,
  artist: 'Artist',
  album: '',
  streamUrl: 'http://x',
  duration: const Duration(minutes: 3),
  source: TrackSource.deezerPreview,
);

Future<T> eventually<T>(
  T? Function() probe, {
  Duration timeout = const Duration(seconds: 8),
}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    final v = probe();
    if (v != null && v != false) return v;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  throw TimeoutException('condition not met');
}

void main() {
  test('PC library syncs with another device both ways', () async {
    SharedPreferences.setMockInitialValues({
      'ascent_liked_tracks_v2': jsonEncode([
        _t('deezer_1', 'Already liked').toJson(),
      ]),
    });
    final pc = ProviderContainer();
    addTearDown(pc.dispose);
    pc.read(libraryControllerProvider);
    final sync = pc.read(syncControllerProvider.notifier);
    await eventually(() => pc.read(libraryControllerProvider).isLibraryLoaded);

    // PC shows a code; the "phone" claims it
    final pairing = await sync.createPairingCode();
    expect(pairing.code, matches(RegExp(r'^\d{6}$')));
    final claim = await HttpClient().postUrl(
      Uri.parse('${AppConstants.syncBaseUrl}/sync/claim'),
    );
    claim.headers.contentType = ContentType.json;
    claim.write(jsonEncode({'code': pairing.code}));
    final key =
        jsonDecode(await utf8.decodeStream(await claim.close()))['key']
            as String;
    await eventually(
      () => pc.read(syncControllerProvider).status == SyncStatus.connected,
    );

    final phone = await WebSocket.connect(
      '${AppConstants.syncBaseUrl.replaceFirst('http', 'ws')}/sync/ws',
      headers: {'authorization': 'Bearer $key'},
    );
    addTearDown(phone.close);
    final inbox = <Map<String, dynamic>>[];
    phone.listen(
      (m) => inbox.add(jsonDecode(m as String) as Map<String, dynamic>),
    );
    bool phoneSaw(String key, bool Function(Map v) test) => inbox.any(
      (m) =>
          m['type'] == 'changes' &&
          (m['items'] as List).any(
            (i) => i['key'] == key && test(i['value'] as Map),
          ),
    );

    // The PC's existing like was uploaded when it linked
    phone.add(jsonEncode({'type': 'hello', 'since': 0}));
    await eventually(
      () => phoneSaw('liked:deezer_1', (v) => v['liked'] == true),
    );

    // Phone creates a playlist -> it appears on the PC
    phone.add(
      jsonEncode({
        'type': 'put',
        'items': [
          {
            'key': 'playlist:pl_phone',
            'value': {
              'playlist': {
                'id': 'pl_phone',
                'name': 'From phone',
                'description': '',
                'createdAt': DateTime.now().toIso8601String(),
                'tracks': [_t('deezer_9', 'Phone song').toJson()],
              },
            },
          },
        ],
      }),
    );
    final playlist = await eventually(
      () => pc
          .read(libraryControllerProvider)
          .playlists
          .where((p) => p.id == 'pl_phone')
          .firstOrNull,
    );
    expect(playlist.name, 'From phone');
    expect(playlist.tracks.single.title, 'Phone song');

    // PC likes and unlikes -> the phone sees both
    final library = pc.read(libraryControllerProvider.notifier);
    await library.toggleLikeTrack(_t('deezer_2', 'Liked on PC'));
    await eventually(
      () => phoneSaw('liked:deezer_2', (v) => v['liked'] == true),
    );
    await library.toggleLikeTrack(_t('deezer_2', 'Liked on PC'));
    await eventually(
      () => phoneSaw('liked:deezer_2', (v) => v['liked'] == false),
    );

    // Phone hides a song -> hidden on the PC
    phone.add(
      jsonEncode({
        'type': 'put',
        'items': [
          {
            'key': 'hidden:deezer_5',
            'value': {'hidden': true, 'track': _t('deezer_5', 'Nope').toJson()},
          },
        ],
      }),
    );
    await eventually(
      () => pc
          .read(libraryControllerProvider)
          .hiddenTracks
          .any((t) => t.id == 'deezer_5'),
    );

    // Nothing bounced back: the PC sent each change only once
    final likes2 = inbox
        .expand((m) => m['type'] == 'changes' ? m['items'] as List : const [])
        .where((i) => i['key'] == 'liked:deezer_2')
        .length;
    expect(likes2, 2);
    await sync.unlink();
  }, timeout: const Timeout(Duration(minutes: 1)));
}
