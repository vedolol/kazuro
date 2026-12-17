import 'package:flutter/material.dart';

class AppConstants {
  // Brand
  static const String appName = 'Kazuro';

  /// The release this build is, e.g. "2026.10.23-2" (set by the release
  /// build with --dart-define=APP_VERSION=...; empty in development builds).
  static const String appVersion = String.fromEnvironment('APP_VERSION');

  // Window constraints
  static const double minWindowWidth = 960.0;
  static const double minWindowHeight = 640.0;
  static const double defaultWindowWidth = 1360.0;
  static const double defaultWindowHeight = 860.0;

  // Layout
  static const double titleBarHeight = 40.0;
  static const double sidebarWidth = 220.0;
  static const double sidePaneWidth = 340.0;
  static const double playerBarHeight = 84.0;

  // Palette
  static const Color background = Color(0xFF0C0C0E);
  static const Color surface = Color(0xFF131316);
  static const Color surfaceRaised = Color(0xFF1B1B1F);
  static const Color border = Color(0x14FFFFFF);
  static const Color hover = Color(0x0DFFFFFF);
  static const Color textPrimary = Color(0xFFF4F4F5);
  static const Color textSecondary = Color(0xFFA1A1AA);
  // At least 4.5:1 against every surface, so small captions stay readable
  static const Color textTertiary = Color(0xFF85858E);
  static const Color defaultAccent = Color(0xFFF4F4F5);
  static const Color liked = Color(0xFFF43F5E);

  // Status colors
  static const Color success = Color(0xFF4ADE80);
  static const Color warning = Color(0xFFFBBF24);
  static const Color danger = Color(0xFFF87171);
  static const Color info = Color(0xFF60A5FA);

  // Covers of collections without a picture
  static const Color slate = Color(0xFF64748B);
  static const Color violet = Color(0xFF8B5CF6);

  // Song links. shareDomain serves the song pages (see link-worker/);
  // linkScheme is how those pages open the app.
  static const String shareDomain = 'music.kazuro.lol';
  static const String linkScheme = 'ascentmusic';

  // The server (link-worker/) for sync between devices, listen along, shared
  // playlists and update checks. Release builds can point elsewhere with
  // --dart-define-from-file=server.local.json (see AGENTS.md).
  static const String syncBaseUrl = String.fromEnvironment(
    'KAZURO_SERVER',
    defaultValue: 'https://sync.kazuro.lol',
  );

  // Discord "Listening to" status. The ID of a Discord application created at
  // discord.com/developers/applications; its name shows in a few places on
  // Discord, so it should be something neutral like "Music". Empty = off.
  static const String discordClientId = '1562895502377492591';

  // APIs
  static const String audiusApp = 'ascent_music';
  static const String audiusBaseUrl = 'https://api.audius.co/v1';
  static const String deezerBaseUrl = 'https://api.deezer.com';
  static const String itunesBaseUrl = 'https://itunes.apple.com';
  static const String lrclibBaseUrl = 'https://lrclib.net/api';
}

/// The type scale: every text size in both apps is one of these.
class AppFont {
  static const double micro = 11; // badges, axis labels
  static const double small = 12; // timestamps, section labels
  static const double caption = 13; // secondary lines, buttons
  static const double body = 14; // default text
  static const double bodyLarge = 15; // song titles on phones
  static const double title = 16; // list and dialog titles
  static const double heading = 20; // shelf and section titles
  static const double headline = 24; // player titles
  static const double display = 28; // page titles
  static const double hero = 40; // collection and artist headers
}

/// Text styles used the same way on many screens.
class AppText {
  static const pageTitle = TextStyle(
    fontSize: AppFont.display,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.6,
    color: AppConstants.textPrimary,
  );
  static const sectionTitle = TextStyle(
    fontSize: AppFont.heading,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.3,
    color: AppConstants.textPrimary,
  );
  static const heroTitle = TextStyle(
    fontSize: AppFont.hero,
    fontWeight: FontWeight.w800,
    letterSpacing: -1.2,
    height: 1.05,
    color: AppConstants.textPrimary,
  );
  static const overline = TextStyle(
    fontSize: AppFont.small,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.6,
    color: AppConstants.textSecondary,
  );
  static const meta = TextStyle(
    fontSize: AppFont.caption,
    color: AppConstants.textSecondary,
  );
}
