// Runs the worker locally against the real Deezer and YouTube APIs:
//   npm test
import { test } from 'node:test';
import assert from 'node:assert/strict';
import worker, { decodeSongId, escapeHtml } from '../src/index.js';

const env = { ANDROID_PACKAGE: '', ANDROID_SHA256: '' };
const get = (path) => worker.fetch(new Request(`https://music.example.com${path}`), env, {});

test('decodes the same ids as the app', () => {
  assert.equal(decodeSongId('D9hU'), 3135556);
  assert.equal(decodeSongId('bad!'), null);
});

test('song page has the song, preview tags and an app link', async () => {
  const res = await get('/D9hU');
  assert.equal(res.status, 200);
  const html = await res.text();
  assert.match(html, /<meta property="og:title" content="[^"]+">/);
  assert.match(html, /<meta property="og:image" content="https:\/\/[^"]+">/);
  assert.match(html, /href="ascentmusic:\/\/play\/D9hU"/);
  assert.doesNotMatch(html, /Get the app/);
  assert.doesNotMatch(html, /deezer\.com|music\.youtube\.com/, 'no links out to other services');
});

test('YouTube-only songs work too', async () => {
  const res = await get('/y/dQw4w9WgXcQ');
  assert.equal(res.status, 200);
  const html = await res.text();
  assert.match(html, /Rick Astley/);
  assert.match(html, /ascentmusic:\/\/play\/y\/dQw4w9WgXcQ/);
});

test('bad links get a 404 page, not an error', async () => {
  assert.equal((await get('/zzzzzzzzzz')).status, 404);
  assert.equal((await get('/not/a/song')).status, 404);
  assert.equal((await get('/y/short')).status, 404);
});

test('song text is escaped before going into the page', () => {
  assert.equal(escapeHtml(`<script>"x" & 'y'`), '&lt;script&gt;&quot;x&quot; &amp; &#39;y&#39;');
});

test('Android verification file is valid JSON', async () => {
  const res = await get('/.well-known/assetlinks.json');
  assert.deepEqual(await res.json(), []);
});

test('update links only serve the app files', async () => {
  assert.equal((await get('/update/download/v2026.10.23-1/other.exe')).status, 404);
  assert.equal((await get('/update/download/bad tag/ascent.music.apk')).status, 404);
  assert.equal((await get('/update/nothing')).status, 404);
});

test('release tags give app versions', async () => {
  const { versionOf } = await import('../src/updates.js');
  assert.equal(versionOf('v2026.10.23-2'), '2026.10.23-2');
});
