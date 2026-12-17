import 'package:flutter/material.dart';

import '../theme/kazuro_palette.dart';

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
  static const double titleBarHeight = 56.0;
  static const double sidebarWidth = 220.0;
  static const double sidePaneWidth = 360.0;
  static const double playerBarHeight = 80.0;

  // Type: Inter, bundled with the shared package
  static const String fontFamily = 'packages/ascent_core/Inter';

  // Palette: chosen in Settings (black with blue gradients by default)
  static Color get background => KazuroPalette.current.background;
  static Color get surface => KazuroPalette.current.surface;
  static Color get surfaceRaised => KazuroPalette.current.surfaceRaised;
  static const Color border = Color(0x1AFFFFFF);
  static const Color hover = Color(0x12FFFFFF);
  static const Color textPrimary = Color(0xFFF4F6FA);
  static const Color textSecondary = Color(0xFFA7AEBD);
  // At least 4.5:1 against every surface, so small captions stay readable
  static const Color textTertiary = Color(0xFF8A92A3);
  static const Color defaultAccent = Color(0xFFF4F6FA);
  static const Color liked = Color(0xFFF43F5E);

  // Glass: translucent white layers over the aurora (no live blur, which
  // is heavy on some GPUs)
  static const Color glass = Color(0x0FFFFFFF);
  static const Color glassStrong = Color(0x1AFFFFFF);
  static const Color glassBorder = Color(0x1FFFFFFF);
  static const Color glassHighlight = Color(0x33FFFFFF);

  /// Floating bars over scrolling content: dark enough to read on anything
  static Color get glassPanel => surfaceRaised.withOpacity(0.9);

  /// Menus, sheets and dialogs: nearly opaque so text over them reads well.
  static Color get popover => surface.withOpacity(0.97);
  static Color get popoverRaised => surfaceRaised.withOpacity(0.97);

  // The interface's own colours (Settings → Appearance): gradients, glows
  // and highlights
  static Color get accentBlue => KazuroPalette.current.main;
  static Color get accentSky => KazuroPalette.current.second;
  static Color get accentDeep => KazuroPalette.current.deep;
  static Color get accentNavy => KazuroPalette.current.night;
  static LinearGradient get blueGradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [accentBlue, accentDeep, accentNavy],
  );

  // Brand: the logo's own colours (match the app icon)
  static const Color brandViolet = Color(0xFF8B5CF6);
  static const Color brandPink = Color(0xFFEC4899);
  static const Color brandOrange = Color(0xFFFB923C);
  static const Color brandBlue = Color(0xFF3B82F6);
  static const LinearGradient brandGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [brandViolet, brandPink, brandOrange],
  );

  // Corner radii
  static const double radiusSmall = 10;
  static const double radiusCard = 16;
  static const double radiusPanel = 24;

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
  static const String linkScheme = 'kazuro';

  /// Link schemes from before the rename: links already shared with them
  /// still open the app.
  static const List<String> oldLinkSchemes = ['ascentmusic'];

  static bool isAppLinkScheme(String scheme) =>
      scheme == linkScheme || oldLinkSchemes.contains(scheme);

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
  static const double headline = 26; // player titles
  static const double display = 32; // page titles
  static const double hero = 48; // collection and artist headers
}

/// Text styles used the same way on many screens.
class AppText {
  static const pageTitle = TextStyle(
    fontSize: AppFont.display,
    fontWeight: FontWeight.w800,
    letterSpacing: -1.0,
    color: AppConstants.textPrimary,
  );
  static const sectionTitle = TextStyle(
    fontSize: AppFont.heading,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.5,
    color: AppConstants.textPrimary,
  );
  static const heroTitle = TextStyle(
    fontSize: AppFont.hero,
    fontWeight: FontWeight.w800,
    letterSpacing: -1.8,
    height: 1.02,
    color: AppConstants.textPrimary,
  );
  static const overline = TextStyle(
    fontSize: AppFont.small,
    fontWeight: FontWeight.w700,
    letterSpacing: 1.2,
    color: AppConstants.textSecondary,
  );
  static const meta = TextStyle(
    fontSize: AppFont.caption,
    color: AppConstants.textSecondary,
  );
}
