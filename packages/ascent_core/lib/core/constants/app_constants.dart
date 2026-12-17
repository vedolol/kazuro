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
  static const double titleBarHeight = 56.0;
  static const double sidebarWidth = 220.0;
  static const double sidePaneWidth = 360.0;
  static const double playerBarHeight = 80.0;

  // Type: Inter, bundled with the shared package
  static const String fontFamily = 'packages/ascent_core/Inter';

  // Palette: black, with blue gradients
  static const Color background = Color(0xFF030407);
  static const Color surface = Color(0xFF0B0D12);
  static const Color surfaceRaised = Color(0xFF13161E);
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
  static const Color glassPanel = Color(0xE60F1219);

  // The interface's blues: gradients, glows and highlights
  static const Color accentBlue = Color(0xFF3B82F6);
  static const Color accentSky = Color(0xFF38BDF8);
  static const Color accentDeep = Color(0xFF1D4ED8);
  static const Color accentNavy = Color(0xFF0B1A3D);
  static const LinearGradient blueGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF2563EB), Color(0xFF1E40AF), accentNavy],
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
