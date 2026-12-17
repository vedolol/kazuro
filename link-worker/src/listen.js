// Listen along: one device hosts playback, other people join with a 6-digit
// code or link and hear the same queue in sync.
//
// The host keeps a WebSocket open and sends its player state (track, queue,
// position, playing) at least once a second. Guests connect to the same
// Durable Object, receive those snapshots and play the same songs locally.
// Nothing from the library is stored here: a room only holds the current
// playback state, the host's name and the guests who joined.
//
// HTTP API (all JSON unless noted):
//   POST /listen/rooms { host, state }        -> { code, roomId, hostToken, ... }
//   GET  /listen/rooms/<code>                 -> room info (for the join sheet)
//   POST /listen/rooms/<code>/join { guest }  -> { guestToken, state, ... }
//   GET  /listen/ws?room=<roomId> (auth)      -> WebSocket
//   GET  /listen/<code>                       -> invite page
// auth = "Authorization: Bearer <hostToken|guestToken>"
//
// WebSocket messages:
//   host -> { type: "state", state, sentAt, reason }
//   host -> { type: "end" }
//   host -> { type: "kick", guestId }
//   guest -> { type: "ping", t }              -> { type: "pong", t, now }
//   guest -> { type: "leave" }
//   server -> { type: "welcome", role, host, state, guests, code, serverNow }
//   server -> { type: "state", state, relayedAt, sentAt, reason }
//   server -> { type: "guests", guests }
//   server -> { type: "host-away" } / { type: "host-back" }
//   server -> { type: "ended", reason }
//   server -> { type: "kicked" }

const CODE_PATTERN = /^\d{6}$/;
const ROOM_ID_PATTERN = /^[A-Za-z0-9_-]{16,64}$/;
const DEVICE_ID_PATTERN = /^[A-Za-z0-9_-]{8,64}$/;
const HOST_GRACE_MS = 45 * 1000;
const GUEST_GRACE_MS = 45 * 1000;
const ROOM_TTL_MS = 4 * 60 * 60 * 1000;
const ENDED_TTL_MS = 10 * 60 * 1000;
const MAX_GUESTS = 10;
const MAX_STATE_BYTES = 256 * 1024;
const MAX_MESSAGE_BYTES = 512 * 1024;
const CREATE_LIMIT = 12; // per IP per hour
const JOIN_LIMIT = 40; // per IP per 10 minutes
const LOOKUP_LIMIT = 80; // per IP per 10 minutes

const json = (data, status = 200) =>
  new Response(JSON.stringify(data), {
    status,
    headers: { 'content-type': 'application/json', 'cache-control': 'no-store' },
  });

const escapeHtml = (s) =>
  String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);

function base64url(bytes) {
  let text = '';
  for (const byte of bytes) text += String.fromCharCode(byte);
  return btoa(text).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function randomToken() {
  return base64url(crypto.getRandomValues(new Uint8Array(32)));
}

function randomId(length = 12) {
  return base64url(crypto.getRandomValues(new Uint8Array(length))).slice(0, length);
}

function randomCode() {
  return String(crypto.getRandomValues(new Uint32Array(1))[0] % 1_000_000).padStart(6, '0');
}

async function tokenHash(token) {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(token));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

function bearer(request) {
  const header = request.headers.get('authorization') || '';
  const token = header.startsWith('Bearer ') ? header.slice(7).trim() : '';
  return /^[A-Za-z0-9_-]{20,100}$/.test(token) ? token : null;
}

function clientIp(request) {
  return (request.headers.get('cf-connecting-ip') || 'unknown').slice(0, 64);
}

async function readJson(request) {
  if (Number(request.headers.get('content-length') || 0) > MAX_MESSAGE_BYTES) return null;
  try {
    const body = await request.json();
    return body && typeof body === 'object' && !Array.isArray(body) ? body : null;
  } catch {
    return null;
  }
}

function cleanHost(raw) {
  if (!raw || typeof raw !== 'object') return null;
  const id = String(raw.id ?? '');
  if (!DEVICE_ID_PATTERN.test(id)) return null;
  return {
    id,
    name: String(raw.name ?? 'Someone').trim().slice(0, 60) || 'Someone',
    platform: String(raw.platform ?? '').slice(0, 20),
  };
}

function cleanGuest(raw) {
  if (!raw || typeof raw !== 'object') return null;
  return {
    name: String(raw.name ?? 'Someone').trim().slice(0, 60) || 'Someone',
    platform: String(raw.platform ?? '').slice(0, 20),
  };
}

/** Only the playback state the apps need; never library data. */
function cleanTrack(raw) {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return null;
  const text = (value, max) => (typeof value === 'string' ? value.slice(0, max) : '');
  const id = text(raw.id, 200);
  if (!id) return null;
  const number = (value, max = 24 * 60 * 60 * 1000) => {
    const n = Number(value);
    return Number.isFinite(n) ? Math.max(0, Math.min(max, Math.round(n))) : 0;
  };
  // Guests need just enough to find the song themselves. Stream links, local
  // file paths and anything unrecognised stay on the host's device.
  const allowed = new Set([
    'videoId',
    'resolvedVideoId',
    'year',
    'deezerAlbumId',
    'deezerArtistId',
    'deezerRank',
    'explicitLyrics',
    'explicitContent',
    'isPreview',
    'releaseDate',
    'genre',
    'genres',
    'playCount',
    'repostCount',
    'uploadDate',
    'channel',
    'fullAlbumDurationMs',
    'format',
    'fileSize',
    'hasLrc',
  ]);
  let extraMetadata = null;
  if (raw.extraMetadata && typeof raw.extraMetadata === 'object' && !Array.isArray(raw.extraMetadata)) {
    extraMetadata = {};
    for (const [key, value] of Object.entries(raw.extraMetadata).slice(0, 40)) {
      if (!allowed.has(key)) continue;
      if (Array.isArray(value)) {
        extraMetadata[key] = value.filter((v) => typeof v === 'string').slice(0, 20).map((v) => v.slice(0, 100));
      } else if (typeof value === 'string') {
        extraMetadata[key] = value.slice(0, 300);
      } else if (typeof value === 'number' || typeof value === 'boolean') {
        extraMetadata[key] = value;
      }
    }
  }
  return {
    id,
    title: text(raw.title, 200) || 'Unknown Title',
    artist: text(raw.artist, 200) || 'Unknown Artist',
    album: text(raw.album, 200) || 'Single',
    artUrl: text(raw.artUrl, 1000) || null,
    durationMs: number(raw.durationMs),
    source: text(raw.source, 40) || 'audiusFull',
    extraMetadata,
    year: Number.isFinite(Number(raw.year)) ? Math.round(Number(raw.year)) : null,
  };
}

function cleanState(raw) {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return null;
  const track = cleanTrack(raw.track);
  let queue = Array.isArray(raw.queue) ? raw.queue.map(cleanTrack).filter(Boolean).slice(0, 100) : [];
  const number = (value, max = 24 * 60 * 60 * 1000) => {
    const n = Number(value);
    return Number.isFinite(n) ? Math.max(0, Math.min(max, Math.round(n))) : 0;
  };
  const text = (value, max) => (typeof value === 'string' ? value.slice(0, max) : '');
  const speed = (() => {
    if (raw.speed == null) return 1;
    const n = Number(raw.speed);
    if (!Number.isFinite(n)) return 1;
    return Math.round(Math.max(0.5, Math.min(2, n)) * 100) / 100;
  })();

  const build = () => ({
    track: track ?? null,
    queue,
    index: Number.isFinite(Number(raw.index)) ? Math.round(Number(raw.index)) : -1,
    positionMs: number(raw.positionMs),
    durationMs: number(raw.durationMs),
    playing: raw.playing === true,
    buffering: raw.buffering === true,
    speed,
    shuffle: raw.shuffle === true,
    repeat: ['off', 'all', 'one'].includes(raw.repeat) ? raw.repeat : 'off',
    source: raw.source == null ? null : text(raw.source, 200),
    reason: text(raw.reason, 20),
    title: text(raw.title, 200),
    artist: text(raw.artist, 200),
    artUrl: text(raw.artUrl, 1000),
  });

  let state = build();
  // A very long queue can push the message over the limit; trim it instead of
  // dropping the update.
  for (const size of [100, 50, 20, 0]) {
    queue = queue.slice(0, size);
    state = build();
    if (JSON.stringify(state).length <= MAX_STATE_BYTES) return state;
  }
  return null;
}

function publicGuests(meta) {
  if (!meta?.guests) return [];
  return Object.values(meta.guests)
    .filter((g) => !g.offlineAt)
    .map((g) => ({ id: g.id, name: g.name, platform: g.platform, joinedAt: g.joinedAt }))
    .sort((a, b) => a.joinedAt - b.joinedAt);
}

function publicHost(meta) {
  return meta?.host
    ? { id: meta.host.id, name: meta.host.name, platform: meta.host.platform }
    : null;
}

const directoryStub = (env) => env.LISTEN_DIRECTORY.get(env.LISTEN_DIRECTORY.idFromName('listen'));
const roomStub = (env, roomId) => env.LISTEN_ROOMS.get(env.LISTEN_ROOMS.idFromName(roomId));

/** Routes /listen/* requests; returns null for other paths. */
export async function handleListen(request, env) {
  const url = new URL(request.url);
  if (!url.pathname.startsWith('/listen/')) return null;

  if (url.pathname === '/listen/ws') {
    const roomId = url.searchParams.get('room') || '';
    if (!ROOM_ID_PATTERN.test(roomId)) return json({ error: 'invalid room' }, 400);
    if (request.headers.get('upgrade') !== 'websocket') return json({ error: 'expected websocket' }, 426);
    return roomStub(env, roomId).fetch(new Request('https://listen/ws', request));
  }

  if (url.pathname === '/listen/rooms' && request.method === 'POST') {
    // Keep the public host so the room's invite url is usable.
    return directoryStub(env).fetch(new Request(new URL('/create', url), request));
  }

  const join = url.pathname.match(/^\/listen\/rooms\/(\d{6})\/join$/);
  if (join && request.method === 'POST') {
    // The code travels in the path; the directory needs it too.
    return directoryStub(env).fetch(new Request(new URL(`/join/${join[1]}`, url), request));
  }

  const info = url.pathname.match(/^\/listen\/rooms\/(\d{6})$/);
  if (info && request.method === 'GET') {
    const resolved = await directoryStub(env).fetch(
      new Request('https://listen/resolve', {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ code: info[1], ip: clientIp(request) }),
      }),
    );
    if (!resolved.ok) return resolved;
    const { roomId } = await resolved.json();
    return roomStub(env, roomId).fetch('https://listen/info');
  }

  const page = url.pathname.match(/^\/listen\/(\d{6})$/);
  if (page && (request.method === 'GET' || request.method === 'HEAD')) {
    const resolved = await directoryStub(env).fetch(
      new Request('https://listen/resolve', {
        method: 'POST',
        headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ code: page[1], ip: clientIp(request) }),
      }),
    );
    let room = null;
    if (resolved.ok) {
      const { roomId } = await resolved.json();
      const response = await roomStub(env, roomId).fetch('https://listen/info');
      if (response.ok) room = await response.json();
    }
    const html = listenPage(room, env, url.href);
    return new Response(html, {
      status: room ? 200 : 404,
      headers: { 'content-type': 'text/html; charset=utf-8', 'cache-control': 'no-store' },
    });
  }

  return null;
}

/** One page per live code. Only maps a code to its room and rate-limits. */
export class ListenDirectory {
  constructor(ctx, env) {
    this.ctx = ctx;
    this.storage = ctx.storage;
    this.env = env ?? ctx.env;
  }

  async fetch(request) {
    const url = new URL(request.url);
    if (url.pathname === '/create') return this.#create(request);
    if (url.pathname === '/resolve') return this.#resolve(request);
    if (url.pathname === '/join' || /^\/join\/\d{6}$/.test(url.pathname)) {
      return this.#join(request);
    }
    return json({ error: 'not found' }, 404);
  }

  async #create(request) {
    const body = await readJson(request);
    if (!body) return json({ error: 'invalid json' }, 400);
    if (!(await this.#allow('create', clientIp(request), CREATE_LIMIT, 60 * 60_000))) {
      return json({ error: 'too many listen alongs, try again later' }, 429);
    }
    const host = cleanHost(body.host);
    if (!host) return json({ error: 'invalid host' }, 400);
    const state = body.state == null ? null : cleanState(body.state);

    const now = Date.now();
    const expiresAt = now + ROOM_TTL_MS;
    for (let attempt = 0; attempt < 20; attempt++) {
      const code = randomCode();
      const existing = await this.storage.get(`code:${code}`);
      if (existing && existing.expiresAt > now) continue;
      const roomId = crypto.randomUUID().replace(/-/g, '');
      const hostToken = randomToken();
      const response = await roomStub(this.env, roomId).fetch('https://listen/create', {
        method: 'POST',
        body: JSON.stringify({
          roomId,
          code,
          host,
          state,
          hostTokenHash: await tokenHash(hostToken),
          now,
          expiresAt,
        }),
      });
      if (!response.ok) continue;
      await this.storage.put(`code:${code}`, { roomId, expiresAt });
      await this.#scheduleCleanup(expiresAt);
      return json({
        code,
        roomId,
        hostToken,
        expiresAt,
        url: `https://${new URL(request.url).host}/listen/${code}`,
      });
    }
    return json({ error: 'could not create a room, try again' }, 503);
  }

  async #resolve(request) {
    const body = await readJson(request);
    if (!body) return json({ error: 'invalid json' }, 400);
    const code = String(body.code ?? '');
    if (!CODE_PATTERN.test(code)) return json({ error: 'wrong or expired code' }, 404);
    if (!(await this.#allow('lookup', clientIp(request), LOOKUP_LIMIT, 10 * 60_000))) {
      return json({ error: 'too many tries, wait a few minutes' }, 429);
    }
    const entry = await this.storage.get(`code:${code}`);
    if (!entry || entry.expiresAt < Date.now()) {
      if (entry) await this.storage.delete(`code:${code}`);
      return json({ error: 'wrong or expired code' }, 404);
    }
    return json({ roomId: entry.roomId, expiresAt: entry.expiresAt });
  }

  async #join(request) {
    const body = await readJson(request);
    if (!body) return json({ error: 'invalid json' }, 400);
    const pathCode = new URL(request.url).pathname.match(/^\/join\/(\d{6})$/)?.[1];
    const code = String(pathCode ?? body.code ?? '');
    if (!CODE_PATTERN.test(code)) return json({ error: 'wrong or expired code' }, 404);
    if (!(await this.#allow('join', clientIp(request), JOIN_LIMIT, 10 * 60_000))) {
      return json({ error: 'too many tries, wait a few minutes' }, 429);
    }
    const entry = await this.storage.get(`code:${code}`);
    if (!entry || entry.expiresAt < Date.now()) {
      if (entry) await this.storage.delete(`code:${code}`);
      return json({ error: 'wrong or expired code' }, 404);
    }
    const response = await roomStub(this.env, entry.roomId).fetch('https://listen/join', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ guest: body.guest, ip: clientIp(request) }),
    });
    if (!response.ok) return response;
    const data = await response.json();
    return json({ ...data, code, expiresAt: entry.expiresAt });
  }

  async #allow(kind, ip, limit, windowMs) {
    const key = `rate:${kind}:${ip}`;
    const now = Date.now();
    const entry = (await this.storage.get(key)) ?? { count: 0, since: now, until: now + windowMs };
    if (now >= entry.until) {
      entry.count = 0;
      entry.since = now;
      entry.until = now + windowMs;
    }
    entry.count++;
    await this.storage.put(key, entry);
    await this.#scheduleCleanup(entry.until);
    return entry.count <= limit;
  }

  async #scheduleCleanup(at) {
    const current = await this.storage.getAlarm();
    if (current === null || current > at) await this.storage.setAlarm(at + 1000);
  }

  async alarm() {
    const now = Date.now();
    let next = null;
    for (const [key, value] of await this.storage.list()) {
      const until = key.startsWith('code:') ? value.expiresAt : value.until;
      if (until == null || until < now) {
        if (until != null) await this.storage.delete(key);
        continue;
      }
      if (next === null || until < next) next = until;
    }
    if (next !== null) await this.storage.setAlarm(next + 1000);
  }
}

/** One listen-along room: the host's live state and its guests. */
export class ListenRoom {
  constructor(ctx, env) {
    this.ctx = ctx;
    this.storage = ctx.storage;
    this.env = env ?? ctx.env;
    this.meta = null;
    this.latest = null;
    this.latestAt = 0;
    this.lastPersist = 0;
  }

  async fetch(request) {
    const url = new URL(request.url);
    if (url.pathname === '/create') return this.#create(request);
    if (url.pathname === '/join') return this.#join(request);
    if (url.pathname === '/info') return this.#info();
    if (url.pathname === '/ws') return this.#ws(request);
    return json({ error: 'not found' }, 404);
  }

  async #load() {
    if (!this.meta) this.meta = (await this.storage.get('meta')) ?? null;
    if (this.meta && this.latest == null) {
      this.latest = this.meta.state ?? null;
      this.latestAt = this.meta.stateAt ?? 0;
    }
    return this.meta;
  }

  async #save() {
    if (this.meta) await this.storage.put('meta', this.meta);
    this.lastPersist = Date.now();
  }

  /** Wakes up for the next room change: expiry, a host or guest grace end. */
  async #scheduleAlarm() {
    const meta = await this.#load();
    if (!meta) return;
    let next = meta.endedAt ? meta.endedAt + ENDED_TTL_MS : meta.expiresAt;
    if (!meta.endedAt) {
      if (meta.hostOfflineAt) {
        next = Math.min(next, meta.hostOfflineAt + HOST_GRACE_MS);
      }
      for (const guest of Object.values(meta.guests)) {
        if (guest.offlineAt) {
          next = Math.min(next, guest.offlineAt + GUEST_GRACE_MS);
        }
      }
    }
    await this.storage.setAlarm(next + 1000);
  }

  async #create(request) {
    const body = await readJson(request);
    if (!body) return json({ error: 'invalid json' }, 400);
    const existing = await this.storage.get('meta');
    if (existing && !existing.endedAt && existing.expiresAt > Date.now()) {
      return json({ error: 'code in use' }, 409);
    }
    if (!CODE_PATTERN.test(String(body.code ?? ''))) return json({ error: 'invalid code' }, 400);
    // The directory routes WebSockets by this id, so it has to be the same
    // one the caller used for this object.
    const roomId = String(body.roomId ?? '');
    if (!ROOM_ID_PATTERN.test(roomId)) return json({ error: 'invalid room' }, 400);
    if (typeof body.hostTokenHash !== 'string' || body.hostTokenHash.length !== 64) {
      return json({ error: 'invalid token' }, 400);
    }
    const now = Number(body.now) || Date.now();
    this.meta = {
      code: String(body.code),
      roomId,
      host: cleanHost(body.host),
      hostTokenHash: body.hostTokenHash,
      state: cleanState(body.state),
      stateAt: now,
      createdAt: now,
      expiresAt: Number(body.expiresAt) || now + ROOM_TTL_MS,
      guests: {},
      endedAt: null,
      hostOfflineAt: null,
    };
    if (!this.meta.host) return json({ error: 'invalid host' }, 400);
    this.latest = this.meta.state;
    this.latestAt = now;
    await this.#save();
    await this.#scheduleAlarm();
    return json({ roomId: this.meta.roomId }, 201);
  }

  async #join(request) {
    const meta = await this.#load();
    if (!meta) return json({ error: 'not found' }, 404);
    if (meta.endedAt) return json({ error: 'this listen along has ended' }, 410);
    if (meta.expiresAt < Date.now()) return json({ error: 'this listen along has expired' }, 410);
    const body = await readJson(request);
    if (!body) return json({ error: 'invalid json' }, 400);
    const guest = cleanGuest(body.guest);
    if (!guest) return json({ error: 'invalid guest' }, 400);
    if (Object.keys(meta.guests).length >= MAX_GUESTS) {
      return json({ error: 'this listen along is full' }, 409);
    }

    const guestId = randomId(12);
    const guestToken = randomToken();
    meta.guests[guestId] = {
      id: guestId,
      name: guest.name,
      platform: guest.platform,
      tokenHash: await tokenHash(guestToken),
      joinedAt: Date.now(),
    };
    await this.#save();
    this.#toHost({ type: 'guests', guests: publicGuests(meta) });
    this.#toGuests({ type: 'guests', guests: publicGuests(meta) });

    return json({
      guestId,
      guestToken,
      roomId: meta.roomId,
      code: meta.code,
      host: publicHost(meta),
      state: this.latest ?? meta.state,
      stateAt: this.latestAt || meta.stateAt || 0,
      guests: publicGuests(meta),
      startedAt: meta.createdAt,
      hostAway: !!meta.hostOfflineAt,
    });
  }

  async #info() {
    const meta = await this.#load();
    if (!meta) return json({ error: 'not found' }, 404);
    return json({
      code: meta.code,
      roomId: meta.roomId,
      host: publicHost(meta),
      state: this.latest ?? meta.state,
      stateAt: this.latestAt || meta.stateAt || 0,
      guests: publicGuests(meta),
      startedAt: meta.createdAt,
      expiresAt: meta.expiresAt,
      live: !meta.endedAt && meta.expiresAt > Date.now(),
      hostAway: !!meta.hostOfflineAt,
      endedAt: meta.endedAt,
    });
  }

  async #ws(request) {
    const meta = await this.#load();
    if (!meta) return json({ error: 'not found' }, 404);
    if (meta.endedAt) return json({ error: 'this listen along has ended' }, 410);
    const token = bearer(request);
    if (!token) return json({ error: 'unauthorized' }, 401);
    const hash = await tokenHash(token);
    let role = null;
    let guestId = null;
    if (hash === meta.hostTokenHash) {
      role = 'host';
    } else {
      const guest = Object.values(meta.guests).find((g) => g.tokenHash === hash);
      if (guest) {
        role = 'guest';
        guestId = guest.id;
      }
    }
    if (!role) return json({ error: 'unauthorized' }, 401);

    // One live socket per device; a reconnect replaces the old one.
    for (const socket of this.ctx.getWebSockets()) {
      const attachment = socket.deserializeAttachment();
      if (!attachment) continue;
      if (attachment.role === role && attachment.id === guestId) {
        try {
          socket.close(4002, 'replaced');
        } catch {}
      }
    }

    const pair = new WebSocketPair();
    const ws = pair[1];
    this.ctx.acceptWebSocket(ws);
    ws.serializeAttachment({ role, id: guestId });
    ws.send(
      JSON.stringify({
        type: 'welcome',
        role,
        guestId,
        code: meta.code,
        roomId: meta.roomId,
        host: publicHost(meta),
        state: this.latest ?? meta.state,
        stateAt: this.latestAt || meta.stateAt || 0,
        guests: publicGuests(meta),
        startedAt: meta.createdAt,
        serverNow: Date.now(),
      }),
    );

    if (role === 'host') {
      const wasAway = !!meta.hostOfflineAt;
      meta.hostOfflineAt = null;
      await this.#save();
      await this.#scheduleAlarm();
      if (wasAway) this.#toGuests({ type: 'host-back' });
    } else {
      const guest = meta.guests[guestId];
      if (guest?.offlineAt) {
        guest.offlineAt = null;
        await this.#save();
        this.#toHost({ type: 'guests', guests: publicGuests(meta) });
      }
    }
    return new Response(null, { status: 101, webSocket: pair[0] });
  }

  async webSocketMessage(ws, raw) {
    if (typeof raw === 'string' && raw.length > MAX_MESSAGE_BYTES) return;
    let msg;
    try {
      msg = JSON.parse(typeof raw === 'string' ? raw : new TextDecoder().decode(raw));
    } catch {
      return;
    }
    const attachment = ws.deserializeAttachment();
    if (!attachment) return;
    const meta = await this.#load();
    if (!meta) return;

    if (msg.type === 'ping') {
      ws.send(JSON.stringify({ type: 'pong', t: msg.t ?? null, now: Date.now() }));
      return;
    }

    if (attachment.role === 'host') {
      if (msg.type === 'state') {
        const state = cleanState(msg.state);
        if (!state || meta.endedAt) return;
        this.latest = state;
        this.latestAt = Date.now();
        meta.state = state;
        meta.stateAt = this.latestAt;
        // Persist track changes right away, heartbeats at most every 10s.
        const now = Date.now();
        if (state.reason === 'track' || state.reason === 'seek' || now - this.lastPersist > 10_000) {
          await this.#save();
        }
        this.#toGuests({
          type: 'state',
          state,
          relayedAt: now,
          sentAt: typeof msg.sentAt === 'number' ? msg.sentAt : null,
          reason: state.reason,
        });
        return;
      }
      if (msg.type === 'end') {
        await this.#end('host-ended');
        return;
      }
      if (msg.type === 'kick') {
        const guestId = String(msg.guestId ?? '');
        const guest = meta.guests[guestId];
        if (!guest) return;
        delete meta.guests[guestId];
        await this.#save();
        for (const socket of this.ctx.getWebSockets()) {
          const a = socket.deserializeAttachment();
          if (a?.role === 'guest' && a.id === guestId) {
            try {
              socket.send(JSON.stringify({ type: 'kicked' }));
              socket.close(4003, 'kicked');
            } catch {}
          }
        }
        this.#toHost({ type: 'guests', guests: publicGuests(meta) });
        this.#toGuests({ type: 'guests', guests: publicGuests(meta) });
        return;
      }
      return;
    }

    if (attachment.role === 'guest') {
      if (msg.type === 'leave') {
        delete meta.guests[attachment.id];
        await this.#save();
        try {
          ws.close(4004, 'left');
        } catch {}
        this.#toHost({ type: 'guests', guests: publicGuests(meta) });
        this.#toGuests({ type: 'guests', guests: publicGuests(meta) });
      }
    }
  }

  async webSocketClose(ws, code) {
    // A replaced (4002) or kicked (4003) socket is not a host leaving, and a
    // room that already ended doesn't need its guest list updated.
    if (code === 4002 || code === 4003) return;
    const attachment = ws.deserializeAttachment();
    const meta = await this.#load();
    if (!attachment || !meta || meta.endedAt) return;
    if (attachment.role === 'host') {
      if (!meta.hostOfflineAt) {
        meta.hostOfflineAt = Date.now();
        await this.#save();
        this.#toGuests({ type: 'host-away' });
        await this.#scheduleAlarm();
      }
      return;
    }
    if (attachment.role === 'guest') {
      const guest = meta.guests[attachment.id];
      // A phone that lost its connection gets a short grace period to come
      // back with the same token; after that the alarm removes it.
      if (guest) {
        guest.offlineAt = Date.now();
        await this.#save();
        await this.#scheduleAlarm();
      }
    }
    try {
      ws.close(code, 'closing');
    } catch {}
  }

  async webSocketError(ws) {
    await this.webSocketClose(ws, 1011);
  }

  async alarm() {
    const meta = await this.#load();
    if (!meta) return;
    const now = Date.now();
    if (meta.endedAt) {
      if (now >= meta.endedAt + ENDED_TTL_MS) {
        await this.storage.deleteAll();
        this.meta = null;
        this.latest = null;
      } else {
        await this.#scheduleAlarm();
      }
      return;
    }
    if (meta.expiresAt <= now) {
      await this.#end('expired');
      return;
    }
    if (meta.hostOfflineAt && now - meta.hostOfflineAt >= HOST_GRACE_MS) {
      await this.#end('host-left');
      return;
    }
    let removedGuest = false;
    for (const [id, guest] of Object.entries(meta.guests)) {
      if (guest.offlineAt && now - guest.offlineAt >= GUEST_GRACE_MS) {
        delete meta.guests[id];
        removedGuest = true;
      }
    }
    if (removedGuest) {
      await this.#save();
      this.#toHost({ type: 'guests', guests: publicGuests(meta) });
      this.#toGuests({ type: 'guests', guests: publicGuests(meta) });
    }
    await this.#scheduleAlarm();
  }

  async #end(reason) {
    const meta = await this.#load();
    if (!meta || meta.endedAt) return;
    meta.endedAt = Date.now();
    meta.state = null;
    await this.#save();
    const message = JSON.stringify({ type: 'ended', reason });
    for (const socket of this.ctx.getWebSockets()) {
      try {
        socket.send(message);
        socket.close(4000, 'ended');
      } catch {}
    }
    await this.storage.setAlarm(meta.endedAt + ENDED_TTL_MS + 1000);
  }

  #toGuests(message) {
    const text = JSON.stringify(message);
    for (const socket of this.ctx.getWebSockets()) {
      if (socket.deserializeAttachment()?.role !== 'guest') continue;
      try {
        socket.send(text);
      } catch {}
    }
  }

  #toHost(message) {
    const text = JSON.stringify(message);
    for (const socket of this.ctx.getWebSockets()) {
      if (socket.deserializeAttachment()?.role !== 'host') continue;
      try {
        socket.send(text);
      } catch {}
    }
  }
}

function listenPage(room, env, url) {
  const host = room?.host?.name ? escapeHtml(room.host.name) : 'Someone';
  const track = room?.state?.track;
  const title = room?.state?.title || track?.title || '';
  const artist = room?.state?.artist || track?.artist || '';
  const art = room?.state?.artUrl || track?.artUrl || '';
  const live = room?.live === true;
  const code = room?.code || '';
  const appLink = `${'ascentmusic'}://listen/${code}`;
  const heading = live ? `${host} is listening` : 'This listen along has ended';
  const description = live
    ? `${title ? `${title}${artist ? ` · ${artist}` : ''}` : 'Join the session'} · Listen along on Kazuro`
    : 'The host ended this listen along.';
  const button = live
    ? `<a class="btn primary" id="open" href="${escapeHtml(appLink)}">Join the listen along</a>`
    : `<a class="btn secondary" href="/">Open Kazuro</a>`;
  return `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${escapeHtml(heading)} · Kazuro</title>
<meta name="description" content="${escapeHtml(description)}">
<meta name="theme-color" content="#0c0c0e">
<meta property="og:site_name" content="Kazuro">
<meta property="og:title" content="${escapeHtml(heading)}">
<meta property="og:description" content="${escapeHtml(description)}">
<meta property="og:url" content="${escapeHtml(url)}">
${art ? `<meta property="og:image" content="${escapeHtml(art)}">` : ''}
<meta property="og:type" content="music.song">
<meta name="twitter:card" content="${art ? 'summary_large_image' : 'summary'}">
<style>
  :root { color-scheme: dark; }
  * { box-sizing: border-box; }
  html, body { margin: 0; min-height: 100%; }
  body {
    min-height: 100vh; display: grid; place-items: center; padding: 28px 20px;
    background: #0c0c0e; color: #f4f4f5;
    font-family: Inter, ui-sans-serif, system-ui, -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
  }
  main { width: min(360px, 100%); text-align: center; }
  .cover {
    width: 220px; height: 220px; margin: 0 auto 26px; border-radius: 14px; overflow: hidden;
    background: #1b1b1f; box-shadow: 0 26px 70px rgba(0,0,0,.55);
  }
  .cover img { width: 100%; height: 100%; object-fit: cover; display: block; }
  .live {
    display: inline-flex; align-items: center; gap: 7px; margin-bottom: 14px;
    padding: 5px 11px; border-radius: 999px; background: rgba(74,222,128,.12);
    color: #4ade80; font-size: 11px; font-weight: 700; letter-spacing: .08em; text-transform: uppercase;
  }
  .dot { width: 6px; height: 6px; border-radius: 50%; background: currentColor; box-shadow: 0 0 0 3px rgba(74,222,128,.16); }
  h1 { font-size: 26px; line-height: 1.15; letter-spacing: -.02em; margin: 0 0 8px; }
  .artist { color: #a1a1aa; margin: 0 0 12px; font-size: 15px; }
  .guests { color: #85858e; font-size: 13px; margin: 0 0 24px; }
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
</style>
</head>
<body>
<main>
  ${art ? `<div class="cover"><img src="${escapeHtml(art)}" alt="" width="220" height="220"></div>` : ''}
  ${live ? '<div class="live"><span class="dot"></span> Live</div>' : ''}
  <h1>${escapeHtml(heading)}</h1>
  <p class="artist">${escapeHtml(title ? `${title}${artist ? ` · ${artist}` : ''}` : description)}</p>
  ${live && room?.guests?.length ? `<p class="guests">${room.guests.length + 1} listening</p>` : ''}
  ${button}
  <div class="hint" id="hint"></div>
  <div class="brand">Kazuro</div>
</main>
${live ? `<script>
  setTimeout(function () { location.href = ${JSON.stringify(appLink)}; }, 350);
  document.getElementById('open').addEventListener('click', function () {
    setTimeout(function () {
      document.getElementById('hint').textContent = "Nothing happened? You need the Kazuro app installed.";
    }, 1500);
  });
</script>` : ''}
</body>
</html>`;
}

export const listenTestHooks = { cleanState, listenPage, CODE_PATTERN };
