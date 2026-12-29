import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {readLocalImage} from '../ui/image-input.js';
import {readPolaroid} from '../ui/polaroid-view.js';
import {readEmblem} from '../ui/seal.js';

const original = readFileSync(new URL('fixtures/oriented.heic', import.meta.url));

test('HEIF works without workers or a registered HEIC MIME type', async t => {
  // Node has no canvas. Inspect the real decoder output where it reaches
  // the browser APIs. The packaged editor tests cover JPEG encoding.
  let closed = false;
  t.after(() => { delete globalThis.ImageData; delete globalThis.createImageBitmap; });
  globalThis.ImageData = class {
    constructor(data, width, height) { Object.assign(this, {data, width, height}); }
  };
  globalThis.createImageBitmap = async (image, x, y, w, h, options) => {
    assert.equal(image.height, 96);
    assert.deepEqual([x, y, w, h], [0, 16, 64, 64]);
    assert.deepEqual([options.resizeWidth, options.resizeHeight], [64, 64]);
    // Clockwise rotation puts blue above yellow on the left of the print.
    const rgb = row => image.data.slice((row * image.width + 16) * 4, (row * image.width + 16) * 4 + 3);
    assert.ok(rgb(32)[2] > 220 && rgb(64)[0] > 220 && rgb(64)[1] > 220);
    return {close() { closed = true; }};
  };
  const bytes = Buffer.from(original);
  bytes.write('mif1', 8);
  await readLocalImage(new File([bytes], 'IMG_1234.HEIF'), () => {}, {heifMaxSide:640});
  assert.ok(closed);
});

test('HEIC imports check bytes, file size and primary dimensions before rendering', async () => {
  await assert.rejects(readPolaroid(new File(['invalid'], 'fake.HEIC', {type:'image/heic'})), /readable/);
  await assert.rejects(readPolaroid(new File([original.subarray(0, 64)], 'cut.heic')), /JPEG or PNG copy/);
  await assert.rejects(readPolaroid({size:10 * 1024 * 1024 + 1}), /10 MB/);
  const large = Buffer.from(original);
  const ispe = large.indexOf('ispe');
  assert.ok(ispe > 0);
  large.writeUInt32BE(10001, ispe + 8);
  large.writeUInt32BE(5000, ispe + 12);
  await assert.rejects(readPolaroid(new File([large], 'huge.heic')), /50 megapixels/);
  await assert.rejects(readEmblem(new File([original], 'seal.png', {type:'image/png'})), /PNG or JPEG/);
});
