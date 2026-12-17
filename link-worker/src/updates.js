// App updates: the apps ask here for the newest release and download it
// through here. Releases live on the app's own repo (vedolol/kazuro). The
// worker reads GitHub with the GITHUB_TOKEN secret, which a private repo
// needs (a fine-grained token with read access to the repo's contents):
//   npx wrangler secret put GITHUB_TOKEN
//
//   GET /update/latest                  {tag, version, notes, publishedAt, windows, android}
//   GET /update/download/<tag>/<file>   redirects to the file's download

// vedolol/kazuro by its GitHub id, so renaming the account or the repo
// doesn't break updates.
const REPO_IDS = ['1500853328'];
const ASSETS = { windows: 'kazuro-setup.exe', android: 'kazuro.apk' };
// What the files were called before the rename to Kazuro (older releases)
const OLD_ASSETS = { windows: 'ascent.music-setup.exe', android: 'ascent.music.apk' };

let cached = null; // {at, etag, repo, release}
let lastError = null; // why the last lookup failed, shown in /update/latest

function github(env, repo, path, init = {}) {
  return fetch(`https://api.github.com/repositories/${repo}${path}`, {
    ...init,
    headers: {
      'user-agent': 'kazuro-links',
      accept: 'application/vnd.github+json',
      ...(env.GITHUB_TOKEN ? { authorization: `Bearer ${env.GITHUB_TOKEN}` } : {}),
      ...(init.headers || {}),
    },
  });
}

// A new release reaches the apps within half a minute. In between, GitHub is
// only asked whether anything changed; those "not modified" answers don't
// count against its rate limit.
async function latestRelease(env) {
  if (cached && Date.now() - cached.at < 30 * 1000) return cached;
  const errors = [];
  for (const repo of REPO_IDS) {
    const sameRepo = cached?.repo === repo;
    const res = await github(env, repo, '/releases/latest', {
      headers: sameRepo && cached.etag ? { 'if-none-match': cached.etag } : {},
    });
    if (res.status === 304 && sameRepo) {
      cached.at = Date.now();
      return cached;
    }
    if (res.ok) {
      cached = { at: Date.now(), etag: res.headers.get('etag'), repo, release: await res.json() };
      lastError = null;
      return cached;
    }
    errors.push(`${repo}: github ${res.status}`);
  }
  lastError = errors.join(', ') + (env.GITHUB_TOKEN ? '' : ' (no GITHUB_TOKEN)');
  // The release known before still stands
  return cached ?? null;
}

/** "v2026.10.23-2" -> "2026.10.23-2" */
export function versionOf(tag) {
  return String(tag || '').replace(/^v/, '');
}

export async function handleUpdates(request, env, url) {
  if (!url.pathname.startsWith('/update/')) return null;
  if (request.method !== 'GET' && request.method !== 'HEAD') return new Response(null, { status: 405 });

  if (url.pathname === '/update/latest') {
    const found = await latestRelease(env);
    const release = found?.release;
    if (!release) return Response.json({ error: 'unavailable', reason: lastError }, { status: 503 });
    const tag = release.tag_name;
    const has = (name) => (release.assets || []).some((a) => a.name === name);
    const link = (platform) => {
      const name = [ASSETS[platform], OLD_ASSETS[platform]].find(has);
      return name ? `${url.origin}/update/download/${encodeURIComponent(tag)}/${name}` : null;
    };
    return Response.json(
      {
        tag,
        version: versionOf(tag),
        notes: release.body || '',
        publishedAt: release.published_at,
        windows: link('windows'),
        android: link('android'),
      },
      { headers: { 'cache-control': 'no-store' } },
    );
  }

  const match = url.pathname.match(/^\/update\/download\/([^/]+)\/([^/]+)$/);
  if (!match) return new Response('Not found', { status: 404 });
  const tag = decodeURIComponent(match[1]);
  const name = match[2];
  if (![...Object.values(ASSETS), ...Object.values(OLD_ASSETS)].includes(name) || !/^v[\w.-]+$/.test(tag)) {
    return new Response('Not found', { status: 404 });
  }
  let repo = null;
  let asset = null;
  for (const id of REPO_IDS) {
    const res = await github(env, id, `/releases/tags/${encodeURIComponent(tag)}`);
    if (!res.ok) continue;
    asset = ((await res.json()).assets || []).find((a) => a.name === name);
    if (asset) {
      repo = id;
      break;
    }
  }
  if (!asset) return new Response('Not found', { status: 404 });

  // GitHub answers with a redirect to a short-lived signed link; pass that on
  // instead of streaming ~80 MB through the worker.
  const file = await github(env, repo, `/releases/assets/${asset.id}`, {
    headers: { accept: 'application/octet-stream' },
    redirect: 'manual',
  });
  const location = file.headers.get('location');
  if (location) return Response.redirect(location, 302);
  if (file.ok) {
    return new Response(file.body, {
      headers: {
        'content-type': 'application/octet-stream',
        'content-disposition': `attachment; filename="${name}"`,
      },
    });
  }
  return new Response('Unavailable', { status: 502 });
}
