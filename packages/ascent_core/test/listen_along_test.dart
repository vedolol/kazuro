import 'package:flutter_test/flutter_test.dart';

import 'package:ascent_core/application/listen_along_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/core/utils/share_links.dart';

ListenGuest _guest(String id, String name, String platform) => ListenGuest(
  id: id,
  name: name,
  platform: platform,
  joinedAt: DateTime.fromMillisecondsSinceEpoch(0),
);

void main() {
  group('listen links', () {
    test('app links carry a six digit code', () {
      expect(parseListenLink('kazuro://listen/123456'), '123456');
      // Links shared before the rename still work
      expect(parseListenLink('ascentmusic://listen/123456'), '123456');
      expect(parseListenLink('AScentMusic://listen/000001'), '000001');
    });

    test('web links on the share domain carry a six digit code', () {
      expect(
        parseListenLink('https://${AppConstants.shareDomain}/listen/123456'),
        '123456',
      );
      expect(
        parseListenLink(
          'https://${AppConstants.shareDomain}/listen/123456/?from=chat',
        ),
        '123456',
      );
    });

    test('wrong codes, hosts and other links are ignored', () {
      expect(parseListenLink('kazuro://listen/12345'), isNull);
      expect(parseListenLink('kazuro://listen/1234567'), isNull);
      expect(parseListenLink('kazuro://listen/12a456'), isNull);
      expect(parseListenLink('kazuro://listen/'), isNull);
      expect(parseListenLink('kazuro://play/123456'), isNull);
      expect(parseListenLink('https://example.com/listen/123456'), isNull);
      expect(
        parseListenLink('https://${AppConstants.shareDomain}/p/abc123'),
        isNull,
      );
      expect(parseListenLink('not a link'), isNull);
    });

    test('invite links round trip', () {
      expect(
        listenLinkFor('123456'),
        'https://${AppConstants.shareDomain}/listen/123456',
      );
      expect(parseListenLink(listenLinkFor('654321')), '654321');
    });
  });

  group('room state', () {
    test('the host and guests are all listeners', () {
      const empty = ListenState(role: ListenRole.host, code: '123456');
      expect(empty.listenerCount, 1);
      final room = empty.copyWith(
        guests: [
          _guest('g1', 'Phone', 'android'),
          _guest('g2', 'PC', 'windows'),
        ],
      );
      expect(room.listenerCount, 3);
    });

    test('a code is shown in two groups', () {
      const host = ListenState(role: ListenRole.host, code: '123456');
      expect(host.codeLabel, '123 456');
      const none = ListenState();
      expect(none.codeLabel, '');
    });

    test('roles drive the badge', () {
      const idle = ListenState();
      expect(idle.isActive, isFalse);
      const host = ListenState(role: ListenRole.host);
      expect(host.isHost, isTrue);
      expect(host.isGuest, isFalse);
      const guestState = ListenState(role: ListenRole.guest);
      expect(guestState.isGuest, isTrue);
      expect(guestState.isActive, isTrue);
    });

    test('copyWith keeps fields and can clear the error', () {
      final error = ListenState(
        role: ListenRole.guest,
        code: '123456',
        error: 'Nope',
      ).copyWith(connected: true, pausedLocally: true);
      expect(error.connected, isTrue);
      expect(error.pausedLocally, isTrue);
      expect(error.error, 'Nope');
      expect(error.copyWith(clearError: true).error, isNull);
      expect(error.role, ListenRole.guest);
      expect(error.code, '123456');
    });

    test('the chosen name stays with the state', () {
      const idle = ListenState(username: 'Kuba');
      expect(idle.username, 'Kuba');
      final host = idle.copyWith(role: ListenRole.host, code: '123456');
      expect(host.username, 'Kuba');
      expect(host.copyWith(hostName: 'Kuba').username, 'Kuba');
    });

    test('guests know whether they are phones', () {
      expect(_guest('g1', 'Phone', 'android').isPhone, isTrue);
      expect(_guest('g2', 'PC', 'windows').isPhone, isFalse);
      expect(_guest('g3', 'Someone', '').isPhone, isFalse);
    });
  });
}
