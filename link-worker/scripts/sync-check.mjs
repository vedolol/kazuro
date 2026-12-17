// End-to-end check of the sync service. Run the worker first
// (`npx wrangler dev --port 8799`), then: node scripts/sync-check.mjs [baseUrl]
import assert from 'node:assert/strict';

const base = process.argv[2] || 'http://127.0.0.1:8799';
const post = async (path, body, key) => {
  const res = await fetch(base + path, {
    method: 'POST',
    headers: { 'content-type': 'application/json', ...(key ? { authorization: `Bearer ${key}` } : {}) },
    body: JSON.stringify(body ?? {}),
  });
  return { status: res.status, body: await res.json() };
};

function device(key) {
  const ws = new WebSocket(base.replace(/^http/, 'ws') + '/sync/ws', { headers: { authorization: `Bearer ${key}` } });
  const inbox = [];
  const waiters = [];
  ws.addEventListener('message', (e) => {
    const msg = JSON.parse(e.data);
    inbox.push(msg);
    for (const w of [...waiters]) if (w.match(msg)) { waiters.splice(waiters.indexOf(w), 1); w.resolve(msg); }
  });
  const opened = new Promise((r, j) => { ws.addEventListener('open', r); ws.addEventListener('error', j); });
  return {
    opened,
    send: (m) => ws.send(JSON.stringify(m)),
    next: (match, ms = 3000) =>
      new Promise((resolve, reject) => {
        const hit = inbox.find(match);
        if (hit) { inbox.splice(inbox.indexOf(hit), 1); return resolve(hit); }
        waiters.push({ match, resolve });
        setTimeout(() => reject(new Error('timeout waiting for message')), ms);
      }),
    close: () => ws.close(),
  };
}

const { body: { key } } = await post('/sync/spaces');
assert.match(key, /^[A-Za-z0-9_-]{43}$/);

// PC connects and likes a song
const pc = device(key);
await pc.opened;
pc.send({ type: 'hello', since: 0 });
const first = await pc.next((m) => m.type === 'changes');
assert.equal(first.items.length, 0);
pc.send({ type: 'put', items: [{ key: 'liked:deezer_1', value: { liked: true, t: 1 } }] });
const echo = await pc.next((m) => m.type === 'changes' && m.items.length);
assert.equal(echo.seq, 1);

// Pair the phone with a code
const pair = await post('/sync/pair', {}, key);
assert.equal(pair.status, 200);
assert.match(pair.body.code, /^\d{6}$/);
const wrong = await post('/sync/claim', { code: pair.body.code === '000000' ? '111111' : '000000' });
assert.equal(wrong.status, 404);
const claim = await post('/sync/claim', { code: pair.body.code });
assert.equal(claim.body.key, key);
assert.equal((await post('/sync/claim', { code: pair.body.code })).status, 404, 'codes are single use');

// Phone joins: uploads its own library without overwriting the PC's copy
const phone = device(claim.body.key);
await phone.opened;
phone.send({ type: 'put', items: [
  { key: 'liked:deezer_1', value: { liked: false, t: 0 }, ifAbsent: true },
  { key: 'playlist:p1', value: { name: 'Gym', tracks: [] }, ifAbsent: true },
] });
phone.send({ type: 'hello', since: 0 });
// The catch-up snapshot (the upload itself is also echoed back first)
// Entries it offered that already exist come straight back
const existing = await phone.next((m) => m.type === 'changes' && m.seq === undefined);
assert.equal(existing.items[0].value.liked, true);
const snap = await phone.next(
  (m) => m.type === 'changes' && m.seq !== undefined && m.items.some((i) => i.key === 'liked:deezer_1'),
);
const merged = Object.fromEntries(snap.items.map((i) => [i.key, i.value]));
assert.equal(merged['liked:deezer_1'].liked, true, 'existing entries win on join');
assert.equal(merged['playlist:p1'].name, 'Gym');

// The PC sees the phone's playlist live
const live = await pc.next((m) => m.type === 'changes' && m.items.some((i) => i.key === 'playlist:p1'));
assert.ok(live);

// Live edit from the phone reaches the PC
phone.send({ type: 'put', items: [{ key: 'hidden:yt_x', value: { hidden: true } }] });
await pc.next((m) => m.type === 'changes' && m.items.some((i) => i.key === 'hidden:yt_x'));

// Presence is relayed, not echoed back to the sender
phone.send({ type: 'presence', presence: { device: 'phone', title: 'Song', playing: true } });
const pres = await pc.next((m) => m.type === 'presence');
assert.equal(pres.presence.title, 'Song');

// A device that was offline catches up from its last seq
pc.close();
phone.send({ type: 'put', items: [{ key: 'liked:deezer_2', value: { liked: true, t: 5 } }] });
await new Promise((r) => setTimeout(r, 300));
const pc2 = device(key);
await pc2.opened;
pc2.send({ type: 'hello', since: echo.seq });
const catchup = await pc2.next((m) => m.type === 'changes');
assert.ok(catchup.items.some((i) => i.key === 'liked:deezer_2'));
assert.ok(!catchup.items.some((i) => i.key === 'liked:deezer_1'), 'only changes after since');

// Open apps announce themselves and everyone gets the list
pc2.send({ type: 'device', device: { id: 'pc-device-1', name: 'PC', platform: 'windows' } });
await phone.next((m) => m.type === 'devices' && m.devices.some((d) => d.id === 'pc-device-1'));
phone.send({ type: 'device', device: { id: 'phone-device-1', name: 'Phone', platform: 'android' } });
await pc2.next((m) => m.type === 'devices' && m.devices.length === 2);

// Remote-control messages go to the device they're for
pc2.send({ type: 'relay', to: 'phone-device-1', msg: { kind: 'cmd', action: 'pause' } });
const relayed = await phone.next((m) => m.type === 'relay');
assert.equal(relayed.from, 'pc-device-1');
assert.equal(relayed.msg.action, 'pause');
phone.send({ type: 'relay', msg: { kind: 'state', playing: true } });
assert.equal((await pc2.next((m) => m.type === 'relay')).msg.kind, 'state');

// Whole values (settings, stats, queues) sync too
phone.send({ type: 'put', items: [{ key: 'value:playback', value: { value: { gapless: true } } }] });
const setting = await pc2.next((m) => m.type === 'changes' && m.items.some((i) => i.key === 'value:playback'));
assert.equal(setting.items[0].value.value.gapless, true);

// A device offering its own value only if there is none gets the existing
// one back (without a seq, so it doesn't skip changes it hasn't seen)
pc2.send({ type: 'put', items: [{ key: 'value:playback', value: { value: { gapless: false } }, ifAbsent: true }] });
const kept = await pc2.next(
  (m) => m.type === 'changes' && m.seq === undefined && m.items.some((i) => i.key === 'value:playback'),
);
assert.equal(kept.items[0].value.value.gapless, true);

// Closing an app takes it off the list
pc2.close();
await phone.next((m) => m.type === 'devices' && !m.devices.some((d) => d.id === 'pc-device-1'));

// Bad requests
assert.equal((await fetch(base + '/sync/ws')).status, 401);
assert.equal((await post('/sync/pair', {}, 'nope')).status, 401);
phone.close();
pc2.close();
console.log('sync check: all passed');
