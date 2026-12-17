// Unit tests for listen along (no network): npm test
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { handleListen, listenTestHooks, ListenRoom } from '../src/listen.js';

const { cleanState, listenPage, CODE_PATTERN } = listenTestHooks;

test('listen codes are six digits', () => {
  assert.equal(CODE_PATTERN.test('123456'), true);
  assert.equal(CODE_PATTERN.test('12345'), false);
  assert.equal(CODE_PATTERN.test('1234567'), false);
  assert.equal(CODE_PATTERN.test('12a456'), false);
});

test('cleanState keeps playback and drops everything else', () => {
  const state = cleanState({
    track: { id: 'deezer:1', title: 'Song' },
    queue: [{ id: 'deezer:1' }, { id: 'deezer:2' }],
    index: 1,
    positionMs: 1234.6,
    durationMs: 200000,
    playing: true,
    buffering: false,
    speed: 0.8,
    shuffle: true,
    repeat: 'all',
    source: 'playlist:1',
    reason: 'track',
    title: 'Song',
    artist: 'Artist',
    artUrl: 'https://example.com/a.jpg',
    library: ['secret'],
    token: 'secret',
  });
  assert.equal(state.track.id, 'deezer:1');
  assert.equal(state.queue.length, 2);
  assert.equal(state.positionMs, 1235);
  assert.equal(state.playing, true);
  assert.equal(state.speed, 0.8);
  assert.equal(state.repeat, 'all');
  assert.equal(state.library, undefined);
  assert.equal(state.token, undefined);
});

test('cleanState rejects non-objects and clamps bad values', () => {
  assert.equal(cleanState(null), null);
  assert.equal(cleanState('x'), null);
  assert.equal(cleanState([]), null);
  const state = cleanState({ positionMs: -5, durationMs: 'x', repeat: 'shuffle' });
  assert.equal(state.positionMs, 0);
  assert.equal(state.durationMs, 0);
  assert.equal(state.speed, 1);
  assert.equal(state.repeat, 'off');
  assert.equal(state.playing, false);
  assert.deepEqual(state.queue, []);
  assert.equal(cleanState({ speed: 0.1 }).speed, 0.5);
  assert.equal(cleanState({ speed: 3 }).speed, 2);
  assert.equal(cleanState({ speed: '1.25' }).speed, 1.25);
});

test('invite page shows the join link and the song', () => {
  const html = listenPage(
    {
      code: '123456',
      live: true,
      host: { name: 'Kuba' },
      guests: [{ id: 'a' }, { id: 'b' }],
      state: { title: 'Song', artist: 'Artist', artUrl: 'https://example.com/a.jpg' },
    },
    {},
    'https://music.example.com/listen/123456',
  );
  assert.match(html, /Kuba is listening/);
  assert.match(html, /Song · Artist/);
  assert.match(html, /href="ascentmusic:\/\/listen\/123456"/);
  assert.match(html, /3 listening/);
  assert.match(html, /og:title/);
});

test('invite page for an ended room has no join link', () => {
  const html = listenPage({ code: '123456', live: false, state: null }, {}, 'https://x/listen/123456');
  assert.match(html, /has ended/);
  assert.doesNotMatch(html, /ascentmusic:\/\/listen/);
});

test('cleanState strips stream links and local paths from tracks', () => {
  const state = cleanState({
    track: {
      id: 'deezer:1',
      title: 'Song',
      streamUrl: 'https://secret.example/audio',
      localFilePath: 'C:\\Users\\someone\\song.flac',
      companionLrcPath: 'C:\\Users\\someone\\song.lrc',
      extraMetadata: {
        videoId: 'abc123',
        deezerAlbumId: 42,
        path: 'C:\\Users\\someone',
        token: 'secret',
      },
    },
    queue: [
      {
        id: 'deezer:2',
        title: 'Next',
        streamUrl: 'https://secret.example/next',
      },
    ],
    index: 0,
  });
  assert.equal(state.track.streamUrl, undefined);
  assert.equal(state.track.localFilePath, undefined);
  assert.equal(state.track.companionLrcPath, undefined);
  assert.equal(state.track.extraMetadata.videoId, 'abc123');
  assert.equal(state.track.extraMetadata.deezerAlbumId, 42);
  assert.equal(state.track.extraMetadata.path, undefined);
  assert.equal(state.track.extraMetadata.token, undefined);
  assert.equal(state.queue[0].streamUrl, undefined);
  assert.equal(state.queue[0].title, 'Next');
});

test('a room keeps the id its Durable Object was reached by', async () => {
  const map = new Map();
  const storage = {
    get: async (key) => map.get(key),
    put: async (key, value) => map.set(key, value),
    delete: async (key) => map.delete(key),
    list: async () => map,
    deleteAll: async () => map.clear(),
    getAlarm: async () => null,
    setAlarm: async () => {},
  };
  const room = new ListenRoom({ storage, env: {} });
  const roomId = 'a'.repeat(32);
  const now = Date.now();
  const created = await room.fetch(
    new Request('https://listen/create', {
      method: 'POST',
      body: JSON.stringify({
        roomId,
        code: '123456',
        host: { id: 'device-123', name: 'Kuba', platform: 'windows' },
        state: { track: { id: 'deezer:1', title: 'Song' }, playing: true },
        hostTokenHash: 'b'.repeat(64),
        now,
        expiresAt: now + 60_000,
      }),
    }),
  );
  assert.equal(created.status, 201);
  assert.equal((await created.json()).roomId, roomId);
  const info = await (await room.fetch(new Request('https://listen/info'))).json();
  assert.equal(info.roomId, roomId);
  assert.equal(info.code, '123456');
  assert.equal(info.state.track.title, 'Song');
});

test('the join and create paths keep what the directory needs', async () => {
  const seen = [];
  const directory = {
    fetch: async (request) => {
      seen.push(request.url);
      return new Response('{}', {
        status: 200,
        headers: { 'content-type': 'application/json' },
      });
    },
  };
  const env = {
    LISTEN_DIRECTORY: { idFromName: () => 'directory', get: () => directory },
  };
  await handleListen(
    new Request('https://music.example.com/listen/rooms/123456/join', {
      method: 'POST',
      body: JSON.stringify({ guest: { name: 'Phone', platform: 'android' } }),
    }),
    env,
  );
  await handleListen(
    new Request('https://music.example.com/listen/rooms', {
      method: 'POST',
      body: JSON.stringify({}),
    }),
    env,
  );
  assert.equal(seen[0], 'https://music.example.com/join/123456');
  assert.equal(seen[1], 'https://music.example.com/create');
});

test('handleListen ignores other paths', async () => {
  const response = await handleListen(new Request('https://music.example.com/D9hU'), {});
  assert.equal(response, null);
});
