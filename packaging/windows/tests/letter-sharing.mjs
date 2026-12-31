import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {gzipSync} from 'node:zlib';
import {defaults} from '../ui/defaults.js';
import {interactiveLetterData, protectInteractiveLetter} from '../ui/interactive-letter.js';
import {encodeLetter, maxBytes, readerURL, safeLength} from '../ui/share.js';
import {decryptPacket, encryptedExport, readPacket, unpack} from '../../../docs/reader/packet.js';
import {readerCover} from '../../../docs/reader/cover.js';

const resource = path => readFileSync(new URL('../../../' + path, import.meta.url), 'utf8');
const template = resource('docs/reader/assets/ProtectedInteractiveLetter.html');
const seal = {text:'A', color:'forest', shape:'oval'};
const data = interactiveLetterData({text:'Dear Zoë,\n\nA little rain today.\fSee you soon!'}, defaults, seal, 'snow');
const json = JSON.parse(JSON.stringify(data));

test('A short letter fits comfortably in a fragment and has no server-side identifier', async () => {
  const fragment = await encodeLetter(data);
  assert.match(fragment, /^v1\.[A-Za-z0-9_-]+$/);
  const url = new URL(readerURL + '#' + fragment);
  assert.ok(url.href.length <= safeLength);
  assert.deepEqual(await unpack(readPacket(url.hash.slice(1)).compressed), json);
  url.hash = '';
  assert.equal(url.href, readerURL);
});

test('Reader links preserve exact passwords and reject an altered packet', async () => {
  const password = ' spring rain 🌿 ';
  const fragment = await encodeLetter(data, password);
  assert.match(fragment, /^p1\.[A-Za-z0-9_-]+$/);
  const packet = readPacket(fragment);
  const next = readPacket(await encodeLetter(data, password));
  assert.notDeepEqual(packet.salt, next.salt);
  assert.notDeepEqual(packet.iv, next.iv);
  assert.deepEqual(await unpack(await decryptPacket(packet, password)), json);
  await assert.rejects(decryptPacket(packet, password.trim()), {name:'OperationError'});
  packet.ciphertext[0] ^= 1;
  await assert.rejects(decryptPacket(packet, password), {name:'OperationError'});
  await assert.rejects(encodeLetter(data, ''), /password/);
});

test('A protected HTML file can be read as data independently of its embedded scripts', async t => {
  globalThis.FileReader = class {
    async readAsDataURL(blob) {
      this.result = 'data:;base64,' + Buffer.from(await blob.arrayBuffer()).toString('base64');
      this.onload();
    }
  };
  t.after(() => { delete globalThis.FileReader; });
  const html = resource('docs/sunday-rain.html');
  const file = await protectInteractiveLetter(template, html, 'password');
  const packet = encryptedExport(file);
  assert.equal(packet.html, true);
  assert.equal(new TextDecoder().decode(await decryptPacket(packet, 'password')), html);
  assert.equal(encryptedExport(html), null);
  const cover = readerCover(template, new URL(readerURL).origin);
  assert.doesNotMatch(cover, /__INKRAIL_ENCRYPTED__|crypto\.subtle\.decrypt/);
  assert.match(cover, /inkrail:unlock/);
  assert.throws(() => readerCover(file.replace('End standalone payload', ''), 'https://example.org'));
});

test('Reject broken versions, incomplete links, invalid gzip and oversized decoded content', async () => {
  for (const fragment of ['v2.AA', 'p1.AA', 'v1.', 'v1.invalid$', 'v1.A', 'v1.0 #/x']) {
    assert.throws(() => readPacket(fragment));
  }
  await assert.rejects(unpack(readPacket('v1.AA').compressed));
  const truncated = gzipSync(JSON.stringify(json)).subarray(0, -1);
  await assert.rejects(unpack(truncated));
  await assert.rejects(unpack(gzipSync(Buffer.alloc(maxBytes+1))), /size limit/);
});
