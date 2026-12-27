import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:window_manager/window_manager.dart';

import 'package:ascent_core/application/audio_player_controller.dart';
import 'package:ascent_core/application/appearance_controller.dart';
import 'package:ascent_core/application/song_link_handler.dart';
import 'package:ascent_core/application/update_controller.dart';

import 'package:ascent_core/data/repositories/unified_music_repository.dart';
import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/presentation/kazuro_ui.dart';

import 'application/download_controller.dart';
import 'application/windows_media_session.dart';
import 'core/platform/gpu_watchdog.dart';
import 'core/platform/link_launch.dart';
import 'core/platform/safe_preferences_store.dart';
import 'core/platform/windows_backdrop.dart';

import 'package:ascent_core/core/utils/share_links.dart';
import 'package:ascent_core/presentation/ui.dart';
import 'package:ascent_core/presentation/update_gate.dart';

import 'presentation/windows_shell/ascent_desktop_scaffold.dart';
import 'presentation/windows_shell/widgets/mini_player.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  // Saves preferences (library, playlists, settings) crash-safely, so a hard
  // reset can't leave the file empty and wipe the library.
  if (Platform.isWindows) await SafePreferencesStore.install();

  // Read the saved look before the first frame, so the window does not start
  // in the default solid style and switch to frosted a moment later.
  await AppearanceController.preload();

  // Opened from a song or listen along link?
  // (kazuro://play/..., kazuro://listen/...)
  final launchLink = args
      .where(
        (a) =>
            parseSongLink(a) != null ||
            parsePlaylistLink(a) != null ||
            parseListenLink(a) != null,
      )
      .firstOrNull;

  // Only one copy at a time: if the app is already open, hand it the link
  // and quit before this copy shows a window.
  if (Platform.isWindows &&
      await LinkLaunch.handOffToRunningInstance(launchLink)) {
    exit(0);
  }

  MediaKit.ensureInitialized();

  // Windows Desktop window frame & stability initialization
  if (Platform.isWindows) {
    try {
      await windowManager.ensureInitialized();

      final initialAppearance = AppearanceController.preloaded;
      const windowOptions = WindowOptions(
        size: Size(
          AppConstants.defaultWindowWidth,
          AppConstants.defaultWindowHeight,
        ),
        minimumSize: Size(
          AppConstants.minWindowWidth,
          AppConstants.minWindowHeight,
        ),
        center: true,
        backgroundColor: Colors.transparent,
        skipTaskbar: false,
        titleBarStyle: TitleBarStyle.hidden,
      );

      await windowManager.waitUntilReadyToShow(windowOptions, () async {
        // Apply the saved look before the window appears, so it never shows
        // a plain frame and then switches to frosted glass.
        if (initialAppearance != null) {
          await _applyWindowAppearance(initialAppearance);
        }
        await windowManager.show();
        if (args.contains(_maximizedArg)) await windowManager.maximize();
        await windowManager.focus();
      });
    } catch (e) {
      debugPrint('[WindowManager] Initialization note: $e');
    }
  }

  final container = ProviderContainer(
    overrides: [
      // Songs downloaded on this PC play from the file, also offline
      downloadedCopyProvider.overrideWith(
        (ref) =>
            (track) => ref
                .read(downloadControllerProvider.notifier)
                .localCopyOf(track),
      ),
    ],
  );
  // The installer closes the app: carry on playing in the new version
  container.read(updateControllerProvider.notifier).beforeInstall = () =>
      container.read(audioPlayerProvider.notifier).saveForRestart();
  // Publish playback to Windows SMTC (media flyout, keys, and external apps)
  if (Platform.isWindows) {
    container.read(windowsMediaSessionProvider);
  }
  // Ready yt-dlp in the background so the first song starts quickly
  unawaited(container.read(musicRepositoryProvider).warmUp());

  if (Platform.isWindows) {
    LinkLaunch.listen((link) async {
      if (await windowManager.isMinimized()) await windowManager.restore();
      await windowManager.show();
      await windowManager.focus();
      if (link != null) container.read(songLinkHandlerProvider).open(link);
    });
    // Release builds only, so `flutter run` sessions don't take over links
    if (kReleaseMode || kProfileMode) {
      LinkLaunch.registerLinkScheme();
      GpuWatchdog.start(() => _restartAfterGpuReset(container, args));
    }
  }

  runApp(
    UncontrolledProviderScope(
      container: container,
      child: const AscentMusicApp(),
    ),
  );

  if (launchLink != null)
    container.read(songLinkHandlerProvider).open(launchLink);
}

const _maximizedArg = '--maximized';
const _gpuResetArg = '--after-gpu-reset=';

/// After a graphics driver reset the window can't draw anymore, so start a
/// fresh copy of the app (which carries on playing) and quit this one.
Future<void> _restartAfterGpuReset(
  ProviderContainer container,
  List<String> args,
) async {
  // Never loop: if the last restart was only minutes ago, keep the music
  // playing in this copy instead of hitting the driver again.
  final last = args
      .where((a) => a.startsWith(_gpuResetArg))
      .map((a) => int.tryParse(a.substring(_gpuResetArg.length)));
  final lastAt = last.isEmpty || last.first == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(last.first!);
  if (lastAt != null &&
      DateTime.now().difference(lastAt) < const Duration(minutes: 5)) {
    debugPrint('[GpuWatchdog] The graphics driver reset again; not restarting');
    return;
  }
  debugPrint('[GpuWatchdog] The graphics driver reset; restarting the app');
  await container.read(audioPlayerProvider.notifier).saveForRestart();
  final maximized = await windowManager.isMaximized().catchError((_) => false);
  // Free the single-instance port, or the new copy would hand off to this one
  await LinkLaunch.stopListening();
  await Process.start(Platform.resolvedExecutable, [
    if (maximized) _maximizedArg,
    '$_gpuResetArg${DateTime.now().millisecondsSinceEpoch}',
  ], mode: ProcessStartMode.detached);
  exit(0);
}

class AscentMusicApp extends ConsumerStatefulWidget {
  const AscentMusicApp({super.key});

  @override
  ConsumerState<AscentMusicApp> createState() => _AscentMusicAppState();
}

class _AscentMusicAppState extends ConsumerState<AscentMusicApp> {
  @override
  void initState() {
    super.initState();
    ref.listenManual(
      appearanceSettingsProvider,
      (_, next) => unawaited(_applyWindowAppearance(next)),
      fireImmediately: true,
    );
  }

  @override
  Widget build(BuildContext context) {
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
          colorScheme: ColorScheme.dark(
            primary: AppConstants.textPrimary,
            surface: AppConstants.surface,
          ),
          fontFamily: AppConstants.fontFamily,
          splashFactory: NoSplash.splashFactory,
          highlightColor: Colors.transparent,
          hoverColor: AppConstants.hover,
          textSelectionTheme: TextSelectionThemeData(
            cursorColor: AppConstants.textPrimary,
            selectionColor: Colors.white.withOpacity(0.2),
          ),
          scrollbarTheme: ScrollbarThemeData(
            thickness: WidgetStateProperty.all(6),
            radius: const Radius.circular(3),
            thumbColor: WidgetStateProperty.all(Colors.white.withOpacity(0.15)),
          ),
          popupMenuTheme: PopupMenuThemeData(
            color: appearance.isFrosted
                ? AppConstants.surfaceRaised.withOpacity(
                    appearance.surfaceOpacity,
                  )
                : AppConstants.surfaceRaised,
            shape: shape,
            textStyle: const TextStyle(
              fontSize: AppFont.caption,
              color: AppConstants.textPrimary,
            ),
          ),
          tooltipTheme: TooltipThemeData(
            decoration: BoxDecoration(
              color: AppConstants.surfaceRaised,
              borderRadius: BorderRadius.circular(appearance.radius(0.6)),
              border: Border.all(color: AppConstants.border),
            ),
            textStyle: const TextStyle(
              fontSize: AppFont.small,
              color: AppConstants.textPrimary,
            ),
          ),
          dialogTheme: DialogThemeData(
            backgroundColor: appearance.isFrosted
                ? AppConstants.surface.withOpacity(appearance.surfaceOpacity)
                : AppConstants.surface,
            shape: shape,
          ),
          cardTheme: CardThemeData(shape: shape),
        ),
      ),
      // A required update covers the whole window below the title bar
      // (which keeps moving and closing the window working)
      builder: (context, child) => AppearanceBackdrop(
        child: Consumer(
          builder: (context, ref, _) => UpdateGate(
            topInset: ref.watch(miniPlayerProvider.select((m) => m.active))
                ? 0
                : AppConstants.titleBarHeight,
            child: child!,
          ),
        ),
      ),
      home: const AscentDesktopScaffold(),
    );
  }
}

Future<void> _applyWindowAppearance(AppearanceSettings appearance) async {
  try {
    final window = await windowManager.getId();
    if (!appearance.isFrosted) {
      disableWindowsFrostedGlass(window);
      await windowManager.setBackgroundColor(AppConstants.background);
      return;
    }
    if (!enableWindowsFrostedGlass(window, appearance.surfaceOpacity)) {
      // No system blur on this PC: keep the window readable instead of
      // showing the desktop straight through the translucent panels.
      debugPrint(
        '[WindowBackdrop] Native blur unavailable; using an opaque background',
      );
      await windowManager.setBackgroundColor(AppConstants.background);
    }
  } catch (error) {
    debugPrint('[WindowBackdrop] Could not apply window effect: $error');
  }
}
