import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:ascent_core/core/constants/app_constants.dart';

/// Opening the app from song links on Windows.
///
/// - Registers the `kazuro://` link type (and the old `ascentmusic://`) for the current user, so the
///   song pages on the share domain can open the app.
/// - Keeps a single copy running: a second launch (e.g. from a link) hands
///   its link to the running window over a loopback-only socket and quits.
class LinkLaunch {
  static const defaultPort = 47813;
  static const _hello = 'ascent.music/1';

  static ServerSocket? _server;

  /// Frees the port (tests, and before the app restarts itself).
  static Future<void> stopListening() async {
    await _server?.close();
    _server = null;
  }

  /// Sends [link] (or just "come to front") to an already running copy.
  /// Returns true if one took it, in which case this copy should exit.
  static Future<bool> handOffToRunningInstance(
    String? link, {
    int port = defaultPort,
  }) async {
    try {
      final socket = await Socket.connect(
        InternetAddress.loopbackIPv4,
        port,
        timeout: const Duration(milliseconds: 300),
      );
      socket.write('$_hello\n${link ?? ''}\n');
      await socket.flush();
      final reply = await utf8.decoder
          .bind(socket)
          .first
          .timeout(const Duration(seconds: 1));
      socket.destroy();
      return reply.startsWith('ok');
    } catch (_) {
      return false;
    }
  }

  /// Accepts hand-offs from later launches; [onLaunch] gets the link, or
  /// null when the app was simply started again.
  static Future<void> listen(
    void Function(String? link) onLaunch, {
    int port = defaultPort,
  }) async {
    try {
      _server = await ServerSocket.bind(InternetAddress.loopbackIPv4, port);
    } catch (e) {
      debugPrint('[LinkLaunch] Could not listen for links: $e');
      return;
    }
    _server!.listen((client) {
      utf8.decoder
          .bind(client)
          .transform(const LineSplitter())
          .take(2)
          .toList()
          .then((lines) {
            // Ignore anything that isn't another copy of this app
            if (lines.isEmpty || lines.first != _hello) {
              client.destroy();
              return;
            }
            client.write('ok\n');
            client.flush().whenComplete(client.destroy);
            final link = lines.length > 1 && lines[1].isNotEmpty
                ? lines[1]
                : null;
            onLaunch(link);
          })
          .catchError((Object _) => client.destroy());
    });
  }

  /// Points `kazuro://` links, and the old `ascentmusic://` ones, at this
  /// exe (per user, no admin needed).
  static Future<void> registerLinkScheme() async {
    if (!Platform.isWindows) return;
    for (final scheme in [
      AppConstants.linkScheme,
      ...AppConstants.oldLinkSchemes,
    ]) {
      await _register(scheme);
    }
  }

  static Future<void> _register(String scheme) async {
    final exe = Platform.resolvedExecutable;
    final key = r'HKCU\Software\Classes\' + scheme;
    final entries = [
      ['add', key, '/ve', '/d', 'URL:${AppConstants.appName}', '/f'],
      ['add', key, '/v', 'URL Protocol', '/d', '', '/f'],
      ['add', '$key\\DefaultIcon', '/ve', '/d', '"$exe",0', '/f'],
      ['add', '$key\\shell\\open\\command', '/ve', '/d', '"$exe" "%1"', '/f'],
    ];
    for (final args in entries) {
      try {
        final result = await Process.run('reg', args);
        if (result.exitCode != 0) {
          debugPrint(
            '[LinkLaunch] reg ${args.join(' ')} failed: ${result.stderr}',
          );
          return;
        }
      } catch (e) {
        debugPrint('[LinkLaunch] Could not register link type: $e');
        return;
      }
    }
  }
}
