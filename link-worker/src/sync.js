// Library sync between a user's devices (Windows app <-> Android app).
//
// A "space" is one user's synced library, identified by a secret key the
// devices keep. Each space is a Durable Object holding entries such as
// `liked:<trackId>`, `hidden:<trackId>` and `playlist:<id>`. Every write gets
// an increasing sequence number; devices hold a WebSocket open, receive every
// change live, and catch up after being offline by asking for changes after
// the last sequence number they saw. Entries are last-writer-wins.
//
// Pairing: a linked device asks for a 6-digit code (valid 10 minutes); the
// new device exchanges it for the space key. Codes live in a single
// "pairing" Durable Object, which also rate-limits guesses.
//
// HTTP API (all JSON):
//   POST /sync/spaces            -> { key }               create a space
//   POST /sync/pair   (auth)     -> { code, expiresAt }   code for a new device
//   POST /sync/claim  { code }   -> { key }               join with a code
//   GET  /sync/ws     (auth)     -> WebSocket
// auth = "Authorization: Bearer <key>"
//
// WebSocket messages:
//   client -> { type: "hello", since }                  catch up after `since`
//   client -> { type: "put", items: [{ key, value, ifAbsent? }] }
//   client -> { type: "presence", presence }            relayed, not stored
//   client -> { type: "device", device: { id, name, platform } }
//                                                        announces an open app
//   client -> { type: "relay", to?, msg }                passed to device `to`
//                                                        (or all others)
//   server -> { type: "changes", items: [{ key, value, seq }], seq }
//   server -> { type: "presence", presence }
//   server -> { type: "devices", devices: [{ id, name, platform }] }
//                                                        open apps, on any change
//   server -> { type: "relay", from, msg }
//
// Devices and relays power remote control between the apps (pick which
// device plays, control it from the other one).

const CODE_TTL_MS = 10 * 60 * 1000;
const MAX_FAILED_CLAIMS = 20; // per IP per 10 minutes
const KEY_PATTERN = /^[A-Za-z0-9_-]{43}$/; // 32 random bytes, base64url
// value:<name> holds whole values: settings, follows, per-device stats, queues
const ENTRY_KEY = /^(liked|hidden|playlist|value):[^\s]{1,200}$/;
const MAX_VALUE_BYTES = 256 * 1024;
const MAX_RELAY_BYTES = 256 * 1024;
const DEVICE_ID = /^[A-Za-z0-9_-]{8,64}$/;

const json = (data, status = 200) =>
  new Response(JSON.stringify(data), { status, headers: { 'content-type': 'application/json' } });

function randomKey() {
  const bytes = crypto.getRandomValues(new Uint8Array(32));
  return btoa(String.fromCharCode(...bytes)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function bearer(request) {
  const header = request.headers.get('authorization') || '';
  const key = header.startsWith('Bearer ') ? header.slice(7).trim() : '';
  return KEY_PATTERN.test(key) ? key : null;
}

const spaceStub = (env, key) => env.SYNC_SPACES.get(env.SYNC_SPACES.idFromName(key));
const pairingStub = (env) => env.SYNC_PAIRING.get(env.SYNC_PAIRING.idFromName('pairing'));

/** Routes /sync/* requests; returns null for other paths. */
export async function handleSync(request, env) {
  const url = new URL(request.url);
  if (!url.pathname.startsWith('/sync/')) return null;
  const path = url.pathname.slice('/sync'.length);

  if (path === '/spaces' && request.method === 'POST') {
    return json({ key: randomKey() });
  }

  if (path === '/pair' && request.method === 'POST') {
    const key = bearer(request);
    if (!key) return json({ error: 'unauthorized' }, 401);
    return pairingStub(env).fetch('https://pairing/create', { method: 'POST', body: JSON.stringify({ key }) });
  }

  if (path === '/claim' && request.method === 'POST') {
    let code = '';
    try {
      code = String((await request.json()).code ?? '').replace(/\D/g, '');
    } catch {}
    if (!/^\d{6}$/.test(code)) return json({ error: 'invalid code' }, 400);
    const ip = request.headers.get('cf-connecting-ip') || 'unknown';
    return pairingStub(env).fetch('https://pairing/claim', { method: 'POST', body: JSON.stringify({ code, ip }) });
  }

  if (path === '/ws') {
    const key = bearer(request);
    if (!key) return json({ error: 'unauthorized' }, 401);
    if (request.headers.get('upgrade') !== 'websocket') return json({ error: 'expected websocket' }, 426);
    return spaceStub(env, key).fetch(request);
  }

  return json({ error: 'not found' }, 404);
}

/** Pairing codes -> space keys, with expiry and guess rate-limiting. */
export class SyncPairing {
  constructor(ctx) {
    this.storage = ctx.storage;
  }

  async fetch(request) {
    const url = new URL(request.url);
    const body = await request.json();
    const now = Date.now();

    if (url.pathname === '/create') {
      let code;
      for (let i = 0; i < 20; i++) {
        const candidate = String(crypto.getRandomValues(new Uint32Array(1))[0] % 1_000_000).padStart(6, '0');
        const existing = await this.storage.get(`code:${candidate}`);
        if (!existing || existing.expiresAt < now) {
          code = candidate;
          break;
        }
      }
      if (!code) return json({ error: 'try again' }, 503);
      const expiresAt = now + CODE_TTL_MS;
      await this.storage.put(`code:${code}`, { key: body.key, expiresAt });
      await this.#scheduleCleanup(expiresAt);
      return json({ code, expiresAt });
    }

    if (url.pathname === '/claim') {
      const ipKey = `fails:${body.ip}`;
      const fails = (await this.storage.get(ipKey)) || { count: 0, since: now };
      if (now - fails.since > CODE_TTL_MS) Object.assign(fails, { count: 0, since: now });
      if (fails.count >= MAX_FAILED_CLAIMS) return json({ error: 'too many attempts, try again later' }, 429);

      const entry = await this.storage.get(`code:${body.code}`);
      if (!entry || entry.expiresAt < now) {
        fails.count++;
        await this.storage.put(ipKey, fails);
        await this.#scheduleCleanup(fails.since + CODE_TTL_MS);
        return json({ error: 'wrong or expired code' }, 404);
      }
      // One use only
      await this.storage.delete(`code:${body.code}`);
      return json({ key: entry.key });
    }

    return json({ error: 'not found' }, 404);
  }

  async #scheduleCleanup(at) {
    const current = await this.storage.getAlarm();
    if (current === null || current > at) await this.storage.setAlarm(at + 1000);
  }

  async alarm() {
    const now = Date.now();
    let next = null;
    for (const [k, v] of await this.storage.list()) {
      const until = k.startsWith('code:') ? v.expiresAt : v.since + CODE_TTL_MS;
      if (until < now) await this.storage.delete(k);
      else if (next === null || until < next) next = until;
    }
    if (next !== null) await this.storage.setAlarm(next + 1000);
  }
}

/** One synced library. Uses WebSocket hibernation so idle spaces cost nothing. */
export class SyncSpace {
  constructor(ctx) {
    this.ctx = ctx;
    this.storage = ctx.storage;
  }

  async fetch(request) {
    const pair = new WebSocketPair();
    this.ctx.acceptWebSocket(pair[1]);
    return new Response(null, { status: 101, webSocket: pair[0] });
  }

  async #seq() {
    return (await this.storage.get('meta:seq')) || 0;
  }

  async #changesSince(since) {
    const items = [];
    for (const [k, v] of await this.storage.list({ prefix: 'e:' })) {
      if (v.seq > since) items.push({ key: k.slice(2), value: v.value, seq: v.seq });
    }
    items.sort((a, b) => a.seq - b.seq);
    return items;
  }

  /** The announced device behind each open socket. */
  #devices(except) {
    const devices = [];
    for (const ws of this.ctx.getWebSockets()) {
      if (ws === except) continue;
      const device = ws.deserializeAttachment()?.device;
      if (device && !devices.some((d) => d.id === device.id)) devices.push(device);
    }
    return devices;
  }

  #broadcastDevices(except) {
    this.#broadcast({ type: 'devices', devices: this.#devices(except) }, except);
  }

  #broadcast(message, except) {
    const text = JSON.stringify(message);
    for (const ws of this.ctx.getWebSockets()) {
      if (ws === except) continue;
      try {
        ws.send(text);
      } catch {}
    }
  }

  async webSocketMessage(ws, raw) {
    let msg;
    try {
      msg = JSON.parse(typeof raw === 'string' ? raw : new TextDecoder().decode(raw));
    } catch {
      return;
    }

    if (msg.type === 'hello') {
      const since = Number.isFinite(msg.since) ? msg.since : 0;
      ws.send(JSON.stringify({ type: 'changes', items: await this.#changesSince(since), seq: await this.#seq() }));
      const presence = await this.storage.get('meta:presence');
      if (presence) ws.send(JSON.stringify({ type: 'presence', presence }));
      ws.send(JSON.stringify({ type: 'devices', devices: this.#devices() }));
      return;
    }

    if (msg.type === 'put' && Array.isArray(msg.items)) {
      let seq = await this.#seq();
      const accepted = [];
      const existing = [];
      for (const item of msg.items.slice(0, 2000)) {
        if (typeof item?.key !== 'string' || !ENTRY_KEY.test(item.key)) continue;
        if (JSON.stringify(item.value ?? null).length > MAX_VALUE_BYTES) continue;
        if (item.ifAbsent) {
          const stored = await this.storage.get(`e:${item.key}`);
          if (stored) {
            // The sender may never have seen it (it predates the sender's
            // seq), so it gets the current value back
            existing.push({ key: item.key, value: stored.value, seq: stored.seq });
            continue;
          }
        }
        seq++;
        await this.storage.put(`e:${item.key}`, { value: item.value, seq });
        accepted.push({ key: item.key, value: item.value, seq });
      }
      if (accepted.length) {
        await this.storage.put('meta:seq', seq);
        // Everyone, including the sender, so all devices advance their seq
        this.#broadcast({ type: 'changes', items: accepted, seq });
      }
      // No seq: it must not move the sender past changes it hasn't received
      if (existing.length) ws.send(JSON.stringify({ type: 'changes', items: existing }));
      return;
    }

    if (msg.type === 'device' && msg.device && typeof msg.device === 'object') {
      const { id, name, platform } = msg.device;
      if (typeof id !== 'string' || !DEVICE_ID.test(id)) return;
      ws.serializeAttachment({
        device: { id, name: String(name ?? 'Device').slice(0, 60), platform: String(platform ?? '').slice(0, 20) },
      });
      this.#broadcastDevices();
      return;
    }

    if (msg.type === 'relay' && msg.msg && typeof msg.msg === 'object') {
      const from = ws.deserializeAttachment()?.device?.id;
      if (!from) return;
      const text = JSON.stringify({ type: 'relay', from, msg: msg.msg });
      if (text.length > MAX_RELAY_BYTES) return;
      for (const other of this.ctx.getWebSockets()) {
        if (other === ws) continue;
        const id = other.deserializeAttachment()?.device?.id;
        if (!id || id === from || (msg.to && id !== msg.to)) continue;
        try {
          other.send(text);
        } catch {}
      }
      return;
    }

    if (msg.type === 'presence' && msg.presence && typeof msg.presence === 'object') {
      const presence = { ...msg.presence, receivedAt: Date.now() };
      if (JSON.stringify(presence).length > 8192) return;
      await this.storage.put('meta:presence', presence);
      this.#broadcast({ type: 'presence', presence }, ws);
    }
  }

  async webSocketClose(ws, code) {
    try {
      ws.close(code, 'closing');
    } catch {}
    if (ws.deserializeAttachment()?.device) this.#broadcastDevices(ws);
  }

  async webSocketError(ws) {
    if (ws.deserializeAttachment()?.device) this.#broadcastDevices(ws);
  }
}
