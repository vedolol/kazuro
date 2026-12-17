<p align="center">
  <img src="docs/images/banner.png" alt="Kazuro" width="100%">
</p>

<p align="center">
  <b>Kazuro</b> is a free music player for <b>Windows</b> and <b>Android</b>, with word-by-word synced lyrics,<br>
  listen-along with friends and a library that stays in sync between your PC and your phone.<br>
  No account, no ads, no tracking.
</p>

<p align="center">
  <a href="https://github.com/vedolol/kazuro/releases/latest"><b>⬇ Download</b></a> ·
  <a href="#features">Features</a> ·
  <a href="#where-the-music-comes-from">Where the music comes from</a> ·
  <a href="#privacy">Privacy</a> ·
  <a href="#build-it-yourself">Build it yourself</a> ·
  <a href="#made-by-ai">Made by AI</a>
</p>

> [!NOTE]
> **Kazuro was built entirely by AI.** It's an experiment to see whether AI can make a real, free music app that can compete with the paid ones. Every line of code, the design, the logo and this README were written by [Claude](https://claude.com/claude-code); a person only gave directions and tested it. More in [Made by AI](#made-by-ai).

---

![Kazuro home screen on Windows](docs/images/home.png)

<table>
  <tr>
    <td width="50%"><img src="docs/images/explore.png" alt="Explore"></td>
    <td width="50%"><img src="docs/images/library.png" alt="Library"></td>
  </tr>
  <tr>
    <td align="center"><sub>Explore: Taste Lab, moods and genres, charts</sub></td>
    <td align="center"><sub>Library: liked songs, playlists, artists, files on your PC</sub></td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/images/lyrics.png" alt="Lyrics tab with word-by-word synced lyrics"></td>
    <td width="50%"><img src="docs/images/settings.png" alt="Settings"></td>
  </tr>
  <tr>
    <td align="center"><sub>Lyrics, word by word</sub></td>
    <td align="center"><sub>Settings</sub></td>
  </tr>
</table>

<p align="center">
  <img src="docs/images/android-home.png" alt="Kazuro on Android: Home" width="30%">
  <img src="docs/images/android-explore.png" alt="Kazuro on Android: Explore" width="30%">
  <img src="docs/images/android-library.png" alt="Kazuro on Android: Library" width="30%">
</p>

<sub>Screenshots use made-up songs and generated cover art.</sub>

## Features

**🎧 Playing music**
- Search songs, artists and albums, and play full songs
- Radio: endless queues of similar songs from any song
- Crossfade, gapless playback, volume levelling and silence trimming
- Equalizer with presets and bass boost
- Playback speed (slowed / sped-up) with or without keeping the pitch
- Sleep timer: after some minutes or at the end of the song

**🎤 Lyrics**
- Synced lyrics, word-by-word where available, that follow the song
- Translate lyrics into your language
- Search for a song by its lyrics
- Share a lyric line as an image

**📚 Your library**
- Liked songs, playlists, hidden songs and local files
- Import playlists from Spotify, YouTube and YouTube Music links
- Follow artists and see their new releases
- Artist and album pages with discography and song credits
- Listening stats

**🎨 Make it yours**
- Colour themes (Midnight, Violet, Rose, Emerald, Sunset and more), or pick your own main, second and background colours
- Background glow you can turn up, down or off, or let it follow the song's cover
- Corner rounding, glass panels and spacing

**🔗 Together**
- **Sync:** link your phone and PC once; liked songs, playlists and settings stay the same on both
- **Listen along:** start a session and friends hear the same song at the same moment
- **Song and playlist links** that open straight in the app
- Control the PC's playback from the phone

**🪟 Windows extras**
- Mini player that stays on top
- Downloads for offline listening
- Discord status ("Listening to…")
- Voice commands: "play my liked songs", "skip", "volume down"…
- Keyboard shortcuts

**🤖 Android extras**
- Lock screen, notification and headset controls
- Offline songs
- Home screen widget

## Where the music comes from

Kazuro doesn't host or sell any music. It's a player that looks things up on these services, right from your device:

| What | From | How |
|---|---|---|
| Full songs | YouTube / YouTube Music | Finds the matching video and plays its audio (with [yt-dlp](https://github.com/yt-dlp/yt-dlp) as a backup) |
| Trending songs | [Audius](https://audius.co) | Audius' open API; artists upload these themselves |
| Charts, artists, albums, previews | [Deezer](https://www.deezer.com) | Deezer's public API |
| Song credits, artist details | [MusicBrainz](https://musicbrainz.org), [Wikidata](https://www.wikidata.org), Deezer | Public APIs |
| Lyrics | [LRCLIB](https://lrclib.net) and other lyrics sites | Looked up by song title and artist |
| Playlist import | Spotify, YouTube | Reads the song list from a link you paste |

Kazuro isn't affiliated with, endorsed by or connected to any of these services. All songs, artwork and lyrics belong to their owners. Please support the artists you listen to.

## Privacy

Kazuro has **no accounts, no ads, no analytics and no tracking**. Your library lives on your device.

The app only talks to our server (`music.kazuro.lol`, a small Cloudflare Worker in [`link-worker/`](link-worker)) for features you choose to use:

| Feature | What goes to the server | How long it stays |
|---|---|---|
| Sync between your devices | Your liked songs, playlists and settings, under a random key only your devices know | Until you unlink |
| Listen along | The song that's playing in the session | While the session is open |
| Shared playlists and song links | The playlist or song you share | So the link keeps working |
| Update check | Nothing about you; it asks for the newest version | — |

Everything else (search, playback, lyrics) goes straight from your device to the services listed above.

## Download

Get the newest version from the **[releases page](https://github.com/vedolol/kazuro/releases/latest)**:

- **Windows 10/11:** `ascent.music-setup.exe`. Installs for your user only, no admin rights needed
- **Android 7+:** `ascent.music.apk`

The app updates itself when a new version is out.

## Build it yourself

Kazuro is built with [Flutter](https://flutter.dev).

```powershell
# Windows
powershell -File windowsapp/tool/fetch_yt_dlp.ps1   # bundles yt-dlp
cd windowsapp
flutter build windows --release --no-tree-shake-icons

# Android (needs the Android SDK and NDK 28)
cd androidapp
flutter build apk --release --no-tree-shake-icons
```

The apps talk to `https://sync.kazuro.lol` by default. To use your own copy of the server, deploy [`link-worker/`](link-worker) and build with `--dart-define=KAZURO_SERVER=https://your-server`.

Release APKs are signed with your own key: put `key.properties` and the keystore in `androidapp/android/` (both are git-ignored).

### Project layout

| Folder | What's in it |
|---|---|
| [`packages/ascent_core`](packages/ascent_core) | Everything both apps share: playback, lyrics, search, sync, the UI kit |
| [`windowsapp`](windowsapp) | The Windows app |
| [`androidapp`](androidapp) | The Android app |
| [`link-worker`](link-worker) | The Cloudflare Worker for song links, sync, listen along and updates |

### Contributing

Pull requests are welcome. Never commit API keys, tokens or signing keys (`key.properties`, `*.jks`, `server.local.json` are git-ignored).

## Disclaimer

Kazuro is a personal, non-commercial project for listening to music that's already freely available online. Using it may go against the terms of service of some of the services above. You're responsible for how you use it.

## Made by AI

Kazuro is an experiment: **can AI build a real music app, free for everyone, that holds up against the paid ones?**

Everything here was written by AI ([Claude](https://claude.com/claude-code), through Claude Code):

- the code of both apps and the server
- the design, the logo and the screenshots
- the tests, the installers and the releases
- this README

The person behind the project only said what they wanted, made the decisions and tried the apps. No code was written by hand.

That also means there will be rough edges. If something breaks, [open an issue](https://github.com/vedolol/kazuro/issues).

## License

Kazuro is free software under the [GNU General Public License v3.0](LICENSE). You can use, study, change and share it. If you share a modified version, it must stay under the same license, with its source code available.

The bundled Inter font is under the SIL Open Font License ([`packages/ascent_core/assets/fonts/Inter-LICENSE.txt`](packages/ascent_core/assets/fonts/Inter-LICENSE.txt)).
