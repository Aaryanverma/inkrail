import {pngHeader} from './letter-images.js';
export {pngHeader};

const maxPixels = 50_000_000;

// Inspect the source before decoding it, including JPEGs with EXIF segments.
function sourcePixels(bytes) {
  if (bytes.length < 24) return 0;
  const data = new DataView(bytes.buffer);
  if (String.fromCharCode(...bytes.subarray(0, 16)) === pngHeader) return data.getUint32(16) * data.getUint32(20);
  if (data.getUint16(0) !== 0xffd8) return 0;
  let i = 2;
  while (i + 8 < bytes.length && bytes[i] === 0xff) {
    while (bytes[i] === 0xff) i++;
    const marker = bytes[i++];
    if (i + 7 > bytes.length || marker === 0xda || marker === 0xd9) break;
    const length = data.getUint16(i);
    if (length < 2 || i + length > bytes.length) break;
    if (marker >= 0xc0 && marker <= 0xcf && ![0xc4,0xc8,0xcc].includes(marker)) {
      return data.getUint16(i + 3) * data.getUint16(i + 5);
    }
    i += length;
  }
  return 0;
}

// A file picker may supply an empty MIME type for an iPhone photo. Check
// the container's file type box before loading the bundled decoder.
function isHEIF(bytes) {
  return bytes.length >= 16 &&
    /^ftyp(?:hei[cxms]|hev[cxms]|mif1|msf1)$/.test(String.fromCharCode(...bytes.subarray(4, 12)));
}

// A fresh worker keeps the editor responsive and releases the decoder's
// high-water memory after each photo. Some local WebView schemes cannot
// start module workers, so keep the bytes until the worker is ready.
async function readHEIF(bytes, maxSide) {
  let worker, timer;
  try {
    worker = new Worker(new URL('./heif-worker.js', import.meta.url), {type:'module'});
  } catch { /* Fall through to the same decoder on the desk. */ }
  if (worker) {
    try {
      const result = await new Promise(resolve => {
        const unavailable = () => resolve('unavailable');
        timer = setTimeout(unavailable, 5000);
        worker.onerror = event => { event.preventDefault(); unavailable(); };
        worker.onmessageerror = unavailable;
        worker.onmessage = ({data}) => {
          if (data !== 'ready') return resolve(data);
          clearTimeout(timer);
          timer = setTimeout(() => resolve(null), 60000);
          worker.postMessage({bytes, maxPixels, maxSide}, [bytes.buffer]);
        };
      });
      if (result !== 'unavailable') return result;
      if (!bytes.byteLength) return null;
    } finally {
      clearTimeout(timer);
      worker.terminate();
    }
  }
  const {decodeHEIF} = await import('./heif.js');
  return decodeHEIF(bytes, maxPixels, maxSide);
}

// Share source limits and orientation-aware decoding for emblems and photos.
export async function readLocalImage(file, render, {heifMaxSide = 0} = {}) {
  if (file.size > 10 * 1024 * 1024) throw new Error('Choose an image up to 10 MB.');
  const bytes = new Uint8Array(await file.arrayBuffer());
  const tooLarge = new Error('Choose an image up to 50 megapixels.');
  if (heifMaxSide && isHEIF(bytes)) {
    const image = await readHEIF(bytes, heifMaxSide).catch(() => null);
    if (image?.tooLarge) throw tooLarge;
    if (!image) throw new Error('Couldn’t read this HEIC or HEIF photo. Try a JPEG or PNG copy.');
    try { return render(image); }
    finally { image.close(); }
  }
  const invalid = new Error(heifMaxSide ? 'Choose a readable JPEG, PNG, HEIC or HEIF photo.' : 'Choose a readable PNG or JPEG image.');
  const pixels = sourcePixels(bytes);
  if (!pixels) throw invalid;
  if (pixels > maxPixels) throw tooLarge;
  const image = new Image();
  image.src = URL.createObjectURL(file);
  try {
    try { await image.decode(); } catch { throw invalid; }
    return render(image);
  } finally {
    URL.revokeObjectURL(image.src);
  }
}
