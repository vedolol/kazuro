import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';

import 'application/media_session.dart';

import 'package:ascent_core/application/connect_controller.dart';
import 'package:ascent_core/application/appearance_controller.dart';
import 'package:ascent_core/application/listen_along_controller.dart';
import 'package:ascent_core/application/listening_stats.dart';
import 'package:ascent_core/application/offline_manager.dart';

import 'application/android_offline_audio_processor.dart';
import 'application/presence_reporter.dart';

import 'package:ascent_core/application/song_link_handler.dart';
import 'package:ascent_core/data/repositories/unified_music_repository.dart';
import 'package:ascent_core/application/sync_controller.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/presentation/kazuro_ui.dart';
import 'package:ascent_core/presentation/ui.dart';
import 'package:ascent_core/presentation/update_gate.dart';

import 'presentation/app_shell.dart';
import 'presentation/shell_state.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  // Read the saved look before the first frame, so the app does not start in
  // the default solid style and switch to frosted a moment later.
  await AppearanceController.preload();

  // Draw behind the status and navigation bars
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.light,
      systemNavigationBarContrastEnforced: false,
    ),
  );

  final container = ProviderContainer(
    overrides: [
      // Android uses the bundled FFmpeg to save slowed copies.
      offlineAudioProcessorProvider.overrideWithValue(
        processAndroidOfflineAudio,
      ),
    ],
  );
  // Ready yt-dlp in the background so the first song starts quickly
  unawaited(container.read(musicRepositoryProvider).warmUp());

  try {
    await AudioService.init(
      builder: () => AscentAudioHandler(container),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.ascent.ascent_music.playback',
        androidNotificationChannelName: 'Playback',
        androidNotificationOngoing: true,
        androidStopForegroundOnPause: true,
      ),
    );
  } catch (e) {
    debugPrint('[main] Media session unavailable: $e');
  }

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const AscentMusicApp(),
    ),
  );

  // Library sync with linked devices, and the phone's song for Discord on a
  // linked PC. Android may drop the connection in the background; reconnect
  // as soon as the app is opened again.
  container.read(syncControllerProvider);
  container.read(connectControllerProvider);
  container.read(listenAlongProvider);
  container.read(presenceReporterProvider);
  container.read(offlineManagerProvider);
  container.read(listeningStatsProvider);
  AppLifecycleListener(
    onResume: () {
      container.read(syncControllerProvider.notifier).reconnectNow();
      container.read(listenAlongProvider.notifier).reconnectNow();
    },
  );

  // Unpack the bundled Python now, so the first song doesn't wait for it
  const MethodChannel('ascent/ytdlp').invokeMethod('run', {
    'args': ['--version'],
  }).ignore();

  _listenForSongLinks(container);
}

/// Plays songs from https://music.kazuro.lol/... and ascentmusic://play/...
/// links, both the one that opened the app and ones arriving while it runs.
void _listenForSongLinks(ProviderContainer container) {
  final appLinks = AppLinks();
  String? lastLink;
  DateTime lastAt = DateTime.fromMillisecondsSinceEpoch(0);

  void open(Uri? uri) {
    if (uri == null) return;
    final link = uri.toString();
    // The same link can arrive both as the initial link and on the stream
    if (link == lastLink &&
        DateTime.now().difference(lastAt) < const Duration(seconds: 5)) {
      return;
    }
    lastLink = link;
    lastAt = DateTime.now();
    container.read(songLinkHandlerProvider).open(link);
  }

  appLinks
      .getInitialLink()
      .then(open)
      .catchError((Object e) => debugPrint('[main] Initial link: $e'));
  appLinks.uriLinkStream.listen(
    open,
    onError: (Object e) => debugPrint('[main] Link: $e'),
  );
}

class AscentMusicApp extends ConsumerWidget {
  const AscentMusicApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(appearanceSettingsProvider);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(appearance.radius()),
      side: const BorderSide(color: AppConstants.border),
    );
    return MaterialApp(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: applyKazuroTheme(
        ThemeData(
          useMaterial3: true,
          brightness: Brightness.dark,
          visualDensity: appearance.visualDensity,
          scaffoldBackgroundColor: appearance.isFrosted
              ? Colors.transparent
              : AppConstants.background,
          colorScheme: const ColorScheme.dark(
            primary: AppConstants.textPrimary,
            surface: AppConstants.surface,
          ),
          fontFamily: AppConstants.fontFamily,
          splashFactory: InkSparkle.splashFactory,
          textSelectionTheme: TextSelectionThemeData(
            cursorColor: AppConstants.textPrimary,
            selectionColor: Colors.white.withOpacity(0.2),
            selectionHandleColor: AppConstants.textPrimary,
          ),
          bottomSheetTheme: const BottomSheetThemeData(
            backgroundColor: Color(0xF70A0C12),
            surfaceTintColor: Colors.transparent,
            showDragHandle: true,
            dragHandleColor: AppConstants.textTertiary,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              side: BorderSide(color: AppConstants.glassBorder),
            ),
          ),
          dialogTheme: DialogThemeData(
            backgroundColor: appearance.isFrosted
                ? AppConstants.surfaceRaised.withOpacity(
                    appearance.surfaceOpacity,
                  )
                : AppConstants.surfaceRaised,
            shape: shape,
          ),
          cardTheme: CardThemeData(shape: shape),
          snackBarTheme: SnackBarThemeData(
            behavior: SnackBarBehavior.floating,
            backgroundColor: AppConstants.surfaceRaised,
            contentTextStyle: const TextStyle(
              fontSize: AppFont.body,
              color: AppConstants.textPrimary,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(appearance.radius()),
              side: const BorderSide(color: AppConstants.border),
            ),
          ),
          appBarTheme: const AppBarTheme(
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
          ),
          pageTransitionsTheme: const PageTransitionsTheme(
            builders: {
              TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
            },
          ),
        ),
      ),
      navigatorKey: rootNavigatorKey,
      // A required update covers every page, sheet and dialog
      builder: (context, child) =>
          AppearanceBackdrop(child: UpdateGate(child: child!)),
      home: const AppShell(),
    );
  }
}
