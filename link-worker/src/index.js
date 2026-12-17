import { handleSync } from './sync.js';
import { handleUpdates } from './updates.js';
import { handleListen } from './listen.js';
export { ListenDirectory, ListenRoom } from './listen.js';

export { SyncPairing, SyncSpace } from './sync.js';
export class PlaylistShare {
  constructor(ctx) {
    this.storage = ctx.storage;
  }

  async fetch(request) {
    if (request.method === 'PUT') {
      const playlist = await request.json();
      await this.storage.put('playlist', playlist);
      return new Response(null, { status: 204 });
    }
    const playlist = await this.storage.get('playlist');
    return playlist ? Response.json(playlist) : new Response(null, { status: 404 });
  }
}

// Kazuro song links: https://<domain>/<id> pages that open the app.
//
// <id> is the Deezer track number in base 62 (see lib/core/utils/share_links.dart
// in the app; both must use the same alphabet), or y/<videoId> for songs that
// only exist on YouTube. Pages carry Open Graph tags so links unfurl in
// Discord, WhatsApp, iMessage etc. (those don't run JavaScript).

const ALPHABET = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz';
const VIDEO_ID = /^[A-Za-z0-9_-]{11}$/;
const PLAYLIST_ID = /^[A-Za-z0-9_-]{10}$/;
const LINK_SCHEME = 'ascentmusic';

export function decodeSongId(id) {
  if (!id || id.length > 10) return null;
  let n = 0;
  for (const ch of id) {
    const digit = ALPHABET.indexOf(ch);
    if (digit < 0) return null;
    n = n * 62 + digit;
  }
  return n > 0 && Number.isSafeInteger(n) ? n : null;
}

export const escapeHtml = (s) =>
  String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);

async function deezerSong(deezerId) {
  const res = await fetch(`https://api.deezer.com/track/${deezerId}`, { cf: { cacheTtl: 86400 } });
  if (!res.ok) return null;
  const t = await res.json();
  if (t.error || !t.title) return null;
  return {
    title: t.title,
    artist: t.artist?.name ?? '',
    album: t.album?.title ?? '',
    cover: t.album?.cover_xl || t.album?.cover_big || '',
  };
}

async function youtubeSong(videoId) {
  const watch = `https://www.youtube.com/watch?v=${videoId}`;
  const res = await fetch(`https://www.youtube.com/oembed?format=json&url=${encodeURIComponent(watch)}`, {
    cf: { cacheTtl: 86400 },
  });
  if (!res.ok) return null;
  const v = await res.json();
  return {
    title: v.title,
    artist: (v.author_name ?? '').replace(/\s*-\s*Topic$/i, ''),
    album: '',
    cover: `https://i.ytimg.com/vi/${videoId}/hqdefault.jpg`,
    letterboxed: true,
  };
}

const STYLE = `
  :root { color-scheme: dark; }
  * { box-sizing: border-box; }
  body {
    margin: 0; min-height: 100vh; display: grid; place-items: center; padding: 24px 16px;
    background: #0c0c0e; color: #f4f4f5; overflow-x: hidden;
    font: 15px/1.45 Inter, ui-sans-serif, system-ui, -apple-system, "Segoe UI", sans-serif;
  }
  .backdrop {
    position: fixed; inset: -10%; z-index: -2; background-size: cover; background-position: center;
    filter: blur(70px) saturate(1.2); opacity: .55; transform: scale(1.1);
  }
  .scrim { position: fixed; inset: 0; z-index: -1; background: linear-gradient(#0c0c0e88, #0c0c0ee6); }
  main { width: min(380px, 100%); text-align: center; }
  .cover {
    width: min(300px, 78vw); aspect-ratio: 1; border-radius: 12px; overflow: hidden; margin: 0 auto;
    box-shadow: 0 24px 60px #0009; background: #1b1b1f;
  }
  .cover img { width: 100%; height: 100%; object-fit: cover; display: block; }
  /* YouTube thumbnails have black bars around 16:9 artwork */
  .cover img.letterboxed { transform: scale(1.34); }
  h1 { font-size: 24px; letter-spacing: -.02em; margin: 24px 0 4px; line-height: 1.2; }
  .artist { color: #a1a1aa; margin: 0 0 28px; }
  .btn {
    display: block; width: 100%; padding: 13px 18px; border-radius: 999px; margin-top: 10px;
    font-weight: 600; text-decoration: none; transition: background .15s, transform .15s;
  }
  .btn:active { transform: scale(.98); }
  .primary { background: #f4f4f5; color: #0c0c0e; }
  .primary:hover { background: #fff; }
  .secondary { background: #ffffff14; color: #f4f4f5; }
  .secondary:hover { background: #ffffff22; }
  .brand { margin-top: 36px; color: #71717a; font-size: 12px; letter-spacing: .02em; }
  .hint { color: #71717a; font-size: 12px; margin-top: 10px; min-height: 1.4em; }
`;

function page({ title, description, image, url, body, backdrop }) {
  return `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${escapeHtml(title)}</title>
<meta name="description" content="${escapeHtml(description)}">
<meta name="theme-color" content="#0c0c0e">
<meta property="og:site_name" content="Kazuro">
<meta property="og:title" content="${escapeHtml(title)}">
<meta property="og:description" content="${escapeHtml(description)}">
<meta property="og:url" content="${escapeHtml(url)}">
${image ? `<meta property="og:image" content="${escapeHtml(image)}">` : ''}
<meta property="og:type" content="music.song">
<meta name="twitter:card" content="${image ? 'summary_large_image' : 'summary'}">
<style>${STYLE}</style>
</head>
<body>
${backdrop ? `<div class="backdrop" style="background-image:url('${escapeHtml(backdrop)}')"></div>` : ''}
<div class="scrim"></div>
${body}
</body>
</html>`;
}

function songPage(song, path, env, url) {
  const appLink = `${LINK_SCHEME}://play/${path}`;
  const label = song.artist ? `${song.title} · ${song.artist}` : song.title;
  return page({
    title: label,
    description: song.album ? `${song.artist} — ${song.album} · Listen on Kazuro` : 'Listen on Kazuro',
    image: song.cover,
    url,
    backdrop: song.cover,
    body: `<main>
  <div class="cover"><img class="${song.letterboxed ? 'letterboxed' : ''}" src="${escapeHtml(song.cover)}" alt="" width="300" height="300"></div>
  <h1>${escapeHtml(song.title)}</h1>
  <p class="artist">${escapeHtml(song.artist)}</p>
  <a class="btn primary" id="open" href="${escapeHtml(appLink)}">Open in Kazuro</a>
  <div class="hint" id="hint"></div>
  <div class="brand">Kazuro</div>
</main>
<script>
  // Try opening the app straight away; if it isn't installed, nothing happens
  // and the buttons are still there.
  setTimeout(function () { location.href = ${JSON.stringify(appLink)}; }, 250);
  document.getElementById('open').addEventListener('click', function () {
    setTimeout(function () {
      document.getElementById('hint').textContent = "Nothing happened? You need the Kazuro app installed.";
    }, 1500);
  });
</script>`,
  });
}

function playlistPage(playlist, id, url) {
  const appLink = `${LINK_SCHEME}://playlist/${id}`;
  const customCover = /^https?:\/\//i.test(playlist.coverUrl || '') ? playlist.coverUrl : '';
  const cover = customCover || playlist.tracks.find((track) => track.artUrl)?.artUrl || '';
  const count = playlist.tracks.length;
  const details = String(playlist.description || '').trim();
  const summary = details || `${count} ${count === 1 ? 'song' : 'songs'} · Open this playlist in Kazuro`;
  return page({
    title: `${playlist.name} · Kazuro`,
    description: summary,
    image: cover,
    url,
    backdrop: cover,
    body: `<main>
  <div class="cover">${cover ? `<img src="${escapeHtml(cover)}" alt="" width="300" height="300">` : ''}</div>
  <h1>${escapeHtml(playlist.name)}</h1>
  <p class="artist">${count} ${count === 1 ? 'song' : 'songs'}</p>
  ${details ? `<p class="artist" style="margin-top:-18px">${escapeHtml(details)}</p>` : ''}
  <a class="btn primary" id="open" href="${escapeHtml(appLink)}">Open playlist in Kazuro</a>
  <div class="hint" id="hint"></div>
  <div class="brand">Kazuro</div>
</main>
<script>
  setTimeout(function () { location.href = ${JSON.stringify(appLink)}; }, 250);
  document.getElementById('open').addEventListener('click', function () {
    setTimeout(function () {
      document.getElementById('hint').textContent = "Nothing happened? You need the Kazuro app installed.";
    }, 1500);
  });
</script>`,
  });
}

function playlistStub(env, id) {
  return env.PLAYLIST_SHARES.get(env.PLAYLIST_SHARES.idFromName(id));
}

function validTrackRef(track) {
  if (!track || typeof track !== 'object') return null;
  const path = String(track.path ?? '');
  const parts = path.split('/');
  const validPath = (parts.length === 1 && decodeSongId(parts[0])) ||
    (parts.length === 2 && parts[0] === 'y' && VIDEO_ID.test(parts[1]));
  if (!validPath) return null;
  return {
    path,
    title: String(track.title ?? '').slice(0, 200),
    artist: String(track.artist ?? '').slice(0, 200),
    artUrl: String(track.artUrl ?? '').slice(0, 1000),
  };
}

async function playlistApi(request, env, url) {
  if (url.pathname === '/api/playlists' && request.method === 'POST') {
    const length = Number(request.headers.get('content-length') || 0);
    if (length > 256 * 1024) return Response.json({ error: 'playlist too large' }, { status: 413 });
    let body;
    try {
      body = await request.json();
    } catch {
      return Response.json({ error: 'invalid json' }, { status: 400 });
    }
    const name = String(body?.name ?? '').trim().slice(0, 120);
    const description = String(body?.description ?? '').trim().slice(0, 500);
    const coverUrl = String(body?.coverUrl ?? '').trim().slice(0, 1000);
    const tracks = Array.isArray(body?.tracks) ? body.tracks.slice(0, 300).map(validTrackRef).filter(Boolean) : [];
    if (!name || tracks.length === 0) return Response.json({ error: 'empty playlist' }, { status: 400 });
    const id = crypto.randomUUID().replace(/-/g, '').slice(0, 10);
    await playlistStub(env, id).fetch('https://playlist/create', {
      method: 'PUT',
      body: JSON.stringify({ name, description, coverUrl, tracks }),
    });
    return Response.json({ id, url: `https://${url.host}/p/${id}`, shared: tracks.length });
  }

  const match = url.pathname.match(/^\/api\/playlists\/([A-Za-z0-9_-]{10})$/);
  if (match && request.method === 'GET') return playlistStub(env, match[1]).fetch('https://playlist/read');
  return null;
}

function homePage(env, url) {
  return page({
    title: 'Kazuro',
    description: 'A clean music player for your desktop.',
    url,
    body: `<main>
  <h1 style="font-size:32px;margin-top:0">Kazuro</h1>
  <p class="artist">A clean music player with word-by-word lyrics.</p>
</main>`,
  });
}

function notFound(env, url) {
  return new Response(
    page({
      title: 'Song not found · Kazuro',
      description: "This link doesn't point to a song.",
      url,
      body: `<main>
  <h1>Song not found</h1>
  <p class="artist">This link doesn't point to a song.</p>
  <a class="btn secondary" href="/">Kazuro</a>
</main>`,
    }),
    { status: 404, headers: { 'content-type': 'text/html; charset=utf-8' } },
  );
}

// Lets Android open song links straight in the app once it exists.
function assetLinks(env) {
  const statements =
    env.ANDROID_PACKAGE && env.ANDROID_SHA256
      ? [
          {
            relation: ['delegate_permission/common.handle_all_urls'],
            target: {
              namespace: 'android_app',
              package_name: env.ANDROID_PACKAGE,
              sha256_cert_fingerprints: env.ANDROID_SHA256.split(',').map((s) => s.trim()),
            },
          },
        ]
      : [];
  return Response.json(statements, { headers: { 'cache-control': 'public, max-age=3600' } });
}

export default {
  async fetch(request, env, ctx) {
    const sync = await handleSync(request, env);
    if (sync) return sync;

    const url = new URL(request.url);
    const listen = await handleListen(request, env);
    if (listen) return listen;
    const update = await handleUpdates(request, env, url);
    if (update) return update;
    const sharedPlaylist = await playlistApi(request, env, url);
    if (sharedPlaylist) return sharedPlaylist;
    if (request.method !== 'GET' && request.method !== 'HEAD') return new Response(null, { status: 405 });

    if (url.pathname === '/.well-known/assetlinks.json') return assetLinks(env);
    if (url.pathname === '/' || url.pathname === '') {
      return new Response(homePage(env, url.href), { headers: { 'content-type': 'text/html; charset=utf-8' } });
    }

    const parts = url.pathname.split('/').filter(Boolean);
    if (parts.length === 2 && parts[0] === 'p' && PLAYLIST_ID.test(parts[1])) {
      const response = await playlistStub(env, parts[1]).fetch('https://playlist/read');
      if (!response.ok) return notFound(env, url.href);
      const playlist = await response.json();
      return new Response(playlistPage(playlist, parts[1], url.href), {
        headers: { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'public, max-age=300' },
      });
    }
    let song = null;
    let path = null;
    if (parts.length === 1) {
      const deezerId = decodeSongId(parts[0]);
      if (deezerId) {
        song = await deezerSong(deezerId);
        path = parts[0];
      }
    } else if (parts.length === 2 && parts[0] === 'y' && VIDEO_ID.test(parts[1])) {
      song = await youtubeSong(parts[1]);
      path = `y/${parts[1]}`;
    }
    if (!song) return notFound(env, url.href);

    return new Response(songPage(song, path, env, url.href), {
      headers: {
        'content-type': 'text/html; charset=utf-8',
        // Song info never changes; let Cloudflare's edge cache it
        'cache-control': 'public, max-age=3600, s-maxage=86400',
      },
    });
  },
};
