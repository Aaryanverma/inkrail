import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {crc32} from 'node:zlib';
import {cardTarget, makeQRCard} from '../ui/qr-card.js';
import {sealLayout} from '../ui/seal-lettering.js';
import {embedLetter, extractLetter, isPNG} from '../ui/qr-data.js';
import {encodeLetter, readerURL, safeLength} from '../ui/share.js';
import {encode} from '../ui/vendor/uqr/uqr.js';
import {decryptPacket, readPacket, unpack} from '../../../docs/reader/packet.js';
import {parseLetter} from '../../../docs/reader/letter.js';

const asset = name => readFileSync(new URL('../../../docs/' + name, import.meta.url));
const art = asset('reader/assets/ReaderCard-file.png');
const photos = parseLetter(asset('sunday-rain.html').toString());

test('Fit whole words, decorative overhangs and joined emoji between the seal ornaments', () => {
  // A centered face with an eight-unit flourish past the right edge.
  const graphemes = new Intl.Segmenter();
  const ctx = {measureText(text) {
    const width = Array.from(graphemes.segment(text)).length * 70;
    return {width, actualBoundingBoxLeft:width / 2, actualBoundingBoxRight:width / 2 + 8,
      actualBoundingBoxAscent:92, actualBoundingBoxDescent:18};
  }};
  assert.deepEqual(sealLayout(ctx, ' ', false).lines, []);
  assert.ok(sealLayout(ctx, 'AV', false).size > sealLayout(ctx, 'Sealed', false).size);
  for (const oval of [false, true]) {
    const words = sealLayout(ctx, 'With love', oval);
    assert.deepEqual(words.lines.map(line => line.text), ['With', 'love']);
    const emoji = '👩🏽‍🎨';
    const {size, lines} = sealLayout(ctx, emoji.repeat(24), oval);
    assert.ok(lines.length >= 2 && lines.length <= 3);
    assert.equal(lines.map(line => line.text).join(''), emoji.repeat(24));
    for (const {text, x, y} of lines) {
      assert.ok(/^(?:👩🏽‍🎨)+$/u.test(text));
      const m = ctx.measureText(text);
      const left = x - size * m.actualBoundingBoxLeft / 100;
      const right = x + size * m.actualBoundingBoxRight / 100;
      assert.ok(Math.abs((left + right) / 2 - 60) < .001);
      assert.ok(right - left <= (oval ? 66.6 : 52.4) + .001);
      assert.ok(y - size * .92 >= 45.1 - (oval ? 15 : 17));
      assert.ok(y + size * .18 <= 45.1 + (oval ? 15 : 17));
    }
  }
});

test('Reject invalid seals before using any artwork or loading a personal image', async t => {
  const fetch = t.mock.method(globalThis, 'fetch', () => { throw Error('Unexpected request'); });
  const seal = {shape:'round', color:'oxblood', text:'IR'};
  for (const invalid of [
    null, {...seal, shape:'../other'}, {...seal, color:'constructor'}, {...seal, text:'   '},
    {...seal, text:'A'.repeat(4097)}, {...seal, emblemPNG:'not an image'}
  ]) await assert.rejects(makeQRCard('v1.YQ', invalid), /valid seal/);
  assert.equal(fetch.mock.callCount(), 0);
});

test('The full reader address counts toward the QR limit. Larger QR targets contain no letter data', () => {
  const fragment = 'v1.' + 'x'.repeat(safeLength - readerURL.length - 4);
  const {direct, url} = cardTarget(fragment);
  assert.ok(direct);
  assert.equal(url, readerURL + '#' + fragment);
  assert.equal(url.length, safeLength);
  const qr = encode(url, {ecc:'M',border:0});
  assert.ok(qr.size <= 177 && qr.size === qr.data.length);
  assert.deepEqual(cardTarget(fragment + 'X'), {direct:false, url:readerURL + '#card'});
  assert.deepEqual(cardTarget(fragment, readerURL + 'another/'), {direct:false, url:readerURL + 'another/#card'});
});

test('Polaroids and their settings round-trip in a single PNG with a standard tEXt checksum', async () => {
  const fragment = await encodeLetter(photos);
  assert.equal(cardTarget(fragment).direct, false);
  const png = Buffer.from(embedLetter(art, fragment));
  assert.ok(isPNG(png));
  const start = art.length - 12;
  assert.equal(png.toString('ascii',start+4,start+24), 'tEXtInkrail\0inkrail:');
  const end = start + 8 + png.readUInt32BE(start);
  assert.equal(png.readUInt32BE(end), crc32(png.subarray(start+4,end)));
  assert.deepEqual(png.subarray(end+4), art.subarray(-12));
  assert.deepEqual(await unpack(readPacket(extractLetter(png)).compressed), JSON.parse(JSON.stringify(photos)));
});

test('A locked photo card carries only the protected packet and keeps the original password', async () => {
  const fragment = await encodeLetter(photos,'a password');
  const card = embedLetter(art, fragment);
  assert.equal(extractLetter(card), fragment);
  assert.equal(cardTarget(fragment).url, readerURL + '#card');
  assert.equal(Buffer.from(card).includes('inkrail:v1.'), false);
  const packet = readPacket(extractLetter(card));
  await assert.rejects(decryptPacket(packet, 'wrong password'));
  assert.deepEqual(await unpack(await decryptPacket(packet, 'a password')), JSON.parse(JSON.stringify(photos)));
});

test('Reject stripped, malformed, truncated, oversized and ambiguous cards', () => {
  assert.throws(() => extractLetter(art), /original PNG sent as a file/);
  assert.throws(() => embedLetter(art, 'v1.<script>'));
  assert.throws(() => extractLetter(new Uint8Array(32 * 1024 * 1024 + 1)));
  const card = Buffer.from(embedLetter(art, 'v1.YWJj'));
  assert.throws(() => embedLetter(card, 'v1.YQ'));
  assert.throws(() => extractLetter(card.subarray(0,-1)));
  const position = art.length - 12;
  const duplicate = Buffer.concat([card.subarray(0,-12),card.subarray(position)]);
  assert.throws(() => extractLetter(duplicate));
  card[position+24] ^= 1;
  assert.throws(() => extractLetter(card));
  card.writeUInt32BE(0xffffffff, position);
  assert.throws(() => extractLetter(card));
});
