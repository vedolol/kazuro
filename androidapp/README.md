# Kazuro for Android

The Android version of Kazuro. It shares the music, lyrics and song-link logic with `../windowsapp`, and has its own phone UI (`lib/presentation/`).

How it differs from Windows:

- **Full songs:** yt-dlp runs inside the app through [youtubedl-android](https://github.com/JunkFood02/youtubedl-android), which bundles Python. See `android/app/src/main/kotlin/.../YtDlp.kt`. It updates yt-dlp itself at most once a day.
- **Background playback:** `lib/application/media_session.dart` (audio_service) drives the media notification, lock screen and headset controls.
- **Song links:** `https://music.kazuro.lol/...` opens the app directly. This needs the domain's `/.well-known/assetlinks.json` to be reachable without Cloudflare's bot check. `kazuro://play/...` links (and the older `ascentmusic://play/...`) work as well.

## Build

```bash
flutter build apk --release
```

The APK ends up in `build/app/outputs/flutter-apk/app-release.apk`. Needs the Android SDK and NDK 28.

## Signing key — back it up

Release builds are signed with `android/app/ascent-release.jks`, whose passwords are in `android/key.properties`. Neither file is in git. **Keep a backup of both.** Phones only accept updates signed with the same key, and the song-link verification on music.kazuro.lol is tied to it (SHA-256 `97:75:EC:99:…:08:12:90`, set in `../link-worker/wrangler.toml`).
