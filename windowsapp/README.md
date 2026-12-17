# Kazuro for Windows

The Windows version of Kazuro (Flutter). It shares its music, lyrics, sync and song-link logic with the Android app through `../packages/ascent_core`, and adds Windows-only features: downloads, the mini player, Discord status, voice commands and the GPU watchdog.

## Build

```powershell
powershell -File tool/fetch_yt_dlp.ps1   # bundles yt-dlp into windows/bundle (not in git)
flutter build windows --release --no-tree-shake-icons
```

The app ends up in `build/windows/x64/runner/Release/`. `installer/ascent_music.iss` (Inno Setup) packs it into a one-file installer; see `../AGENTS.md`.
