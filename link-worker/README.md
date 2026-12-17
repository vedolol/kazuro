# ascent.music song links

A Cloudflare Worker that serves `https://music.kazuro.lol/<song id>` pages. Each page shows the song with an **Open in ascent.music** button, and links unfurl with the cover and title in Discord, WhatsApp, iMessage and similar apps.

| Path | What it serves |
| --- | --- |
| `/<id>` | Song page. The id is the Deezer track number in base 62 (same encoding as `lib/core/utils/share_links.dart`). |
| `/y/<videoId>` | Song page for songs that are only on YouTube. |
| `/` | Simple landing page. |
| `/.well-known/assetlinks.json` | Lets the Android app open these links directly (empty until it exists). |
| `/sync/*` | Library and settings sync between the user's devices (`src/sync.js`). |
| `/listen/*` | Listen along rooms: create, join, live WebSocket and the `/listen/<code>` invite page (`src/listen.js`). |
| `/update/latest`, `/update/download/<tag>/<file>` | In-app updates: the newest release on `vedolol/kazuro` (`src/updates.js`). |

## In-app updates

While the repo is private, the worker reads its releases with a GitHub token. Create a fine-grained token with read-only **Contents** access to `vedolol/kazuro`, then:

   ```bash
   npx wrangler secret put GITHUB_TOKEN
   ```

## Deploy

You need a free Cloudflare account, and your domain's DNS must be on Cloudflare.

The domain is set in `wrangler.toml` and must match `shareDomain` in `lib/core/constants/app_constants.dart`.

From this folder, log in and deploy:

   ```bash
   npx wrangler login
   ```

   ```bash
   npx wrangler deploy
   ```

   Cloudflare creates the DNS record and HTTPS certificate for the custom domain automatically.

## Test locally

```bash
npm test
```

This runs the worker against the real Deezer and YouTube APIs. To click around in a browser, run `npx wrangler dev` and open `http://localhost:8787/D9hU`.

## Android

Once the Android app exists, set `ANDROID_PACKAGE` (e.g. `com.ascent.ascent_music`) and `ANDROID_SHA256` (the app's signing certificate fingerprint) in `wrangler.toml` and deploy again.

