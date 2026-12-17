# Notes for coding agents

## Repository

- `packages/ascent_core/`: the logic both apps share (`application`, `data`, `domain`, `core`, and the update/continue banners in `presentation`). Both apps depend on it by path; change shared logic here, once. Platform differences are `Platform.isAndroid` checks or providers the app overrides (e.g. `downloadedCopyProvider`, overridden in the Windows `main.dart`).
- `packages/ascent_core/lib/presentation/ui.dart`: the UI kit both apps use (Artwork, IconCover, Pressable buttons with keyboard focus, skeleton placeholders, HeartPop, PlayingBars, HeroBackdrop). Text sizes come from `AppFont` and shared styles from `AppText`, colors from `AppConstants` (including `success`/`warning`/`danger`/`info`). Avoid hand-typed font sizes and hex colors in the apps.
- `windowsapp/`: the Windows app (Flutter): its UI plus Windows-only features (downloads, Discord, mini player, GPU watchdog).
- `androidapp/`: the Android app (Flutter): its UI plus the media session, offline-download UI and Kotlin channels.
- `link-worker/`: the Cloudflare Worker for song links, sync between devices, in-app updates and listen-along rooms.
- Privacy: the apps send nothing about the user to any server of ours except what a feature they use needs (sync, listen along, shared playlists, update checks). No telemetry, analytics or crash reports, and never personal info such as Discord usernames or IP addresses.

## After every change: publish a release

After each change to either app, build both apps and put the newest executables in a new GitHub release on this repo, **vedolol/kazuro**. (The old vedolol/ascent-music-releases is only a fallback for the update server; don't publish there.)

```powershell
# Windows: one installer exe (Inno Setup, installed per-user via winget JRSoftware.InnoSetup)
cd windowsapp
flutter build windows --release --no-tree-shake-icons --dart-define=APP_VERSION=YYYY.MM.DD-N --dart-define-from-file=../server.local.json
# Package build/windows/x64/runner/Release as dist/ascent.music/:
#   rename ascent_music.exe -> ascent.music.exe,
#   drop yt-dlp/yt-dlp.exe.updated and flutter_acrylic_plugin.dll
& "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe" /Q /DAppVersion=YYYY.MM.DD installer/ascent_music.iss
# -> dist/ascent.music-setup.exe (from Git Bash, set MSYS_NO_PATHCONV=1 so /Q isn't mangled)

# Android
cd androidapp
flutter build apk --release --no-tree-shake-icons --dart-define=APP_VERSION=YYYY.MM.DD-N --dart-define-from-file=../server.local.json
# build/app/outputs/flutter-apk/app-release.apk -> ascent.music.apk

gh release create vYYYY.MM.DD-N ascent.music-setup.exe ascent.music.apk --repo vedolol/kazuro --target main --latest --title "..." --notes "what changed"
```

Rules:

- Ship Windows as the single `ascent.music-setup.exe` (not a zip of the folder). Keep the installer's AppId unchanged so new versions upgrade in place.
- Pass `--dart-define=APP_VERSION=` with the release's version (the tag without `v`) to both builds. The apps compare it with the newest release to offer updates; builds without it never update themselves.
- Always pass `--dart-define-from-file=../server.local.json` while it exists. It holds the server address (`KAZURO_SERVER`) the installed apps reach for sync, listen along and **updates**; without it a build uses `https://sync.kazuro.lol`, which only works once that host isn't behind Cloudflare's bot challenge. A build pointing at an unreachable server can never update itself again. Never commit that file or put a `*.workers.dev` address in the code (it contains the Cloudflare account name).
- Always use `--no-tree-shake-icons`. Icon tree-shaking drops lucide icons the app uses, and they show up blank.
- Name releases by date, e.g. `v2026.10.23-1`, `v2026.10.23-2`.
- Mark the newest release as latest, and say in the notes what changed.
- Commit and push the source before creating the release.
- After changing `link-worker/`, deploy it (`cd link-worker; npx wrangler deploy`). Updates need its `GITHUB_TOKEN` secret (see link-worker/README.md).

## Setup that isn't in git

- **yt-dlp:** `windowsapp/windows/bundle/yt-dlp` isn't in git. Restore it with `powershell -File windowsapp/tool/fetch_yt_dlp.ps1` before building Windows.
- **Android signing:** `androidapp/android/key.properties` and `androidapp/android/app/ascent-release.jks` aren't in git and must never be committed. Without them, release APKs can't be signed as the same app, and phones can't update.

## Gotchas

- media_kit's Windows libmpv has only the `equalizer` audio filter. One unknown filter makes mpv reject the whole `af` chain. Loudness and silence skipping use ffmpeg instead: see `audio_analysis_service.dart`.
- Voice commands (Windows only) use SAPI behind Windows' echo-cancelling capture DSP: `windowsapp/windows/runner/voice_listener.cpp`, channel `ascent/voice`. Keep the recognizer inactive while adding phrases: it would block waiting for sound. `VoiceConfig::test_wav` feeds it a 16 kHz mono wav instead of the microphone.
- Live tests hit real services and flake when run in parallel. Run them with `flutter test -j 1 --dart-define-from-file=../server.local.json`. The shared package's own tests: `cd packages/ascent_core; flutter test`.
- Sync: values other than the library go through `SyncController.syncValue` (settings, follows, recently played) and `watchValues` (per-device values: `stats:<device>`, `session:<device>`). The server only accepts `liked:`, `hidden:`, `playlist:` and `value:` keys.
