const graphemes = new Intl.Segmenter();
export const sealShapes = {round:'Round', oval:'Oval', scalloped:'Scalloped'};
export const sealColors = {oxblood:'Oxblood', forest:'Forest', navy:'Navy', plum:'Plum'};
export const defaultSeal = Object.freeze({text:'Sealed', shape:'round', color:'oxblood'});
export const sealTextLimit = 24;
const emblemSize = 192;
const emblemBytes = 128 * 1024;
const pngHeader = '\x89PNG\r\n\x1a\n\0\0\0\rIHDR';
const checkedEmblems = new WeakMap();

export function hasLetterText(text) {
  return typeof text === 'string' && /\P{White_Space}/u.test(text);
}

export function limitSealText(text) {
  let count = 0;
  for (const {index} of graphemes.segment(text)) {
    if (count++ === sealTextLimit) return text.slice(0, index);
  }
  return text;
}

// Validate saved data before using it in an image URL or a Markdown attribute.
function validEmblem(value) {
  if (typeof value !== 'string' || value.length > Math.ceil(emblemBytes / 3) * 4) return false;
  let png;
  try { png = atob(value); } catch { return false; }
  if (png.length < 57 || png.length > emblemBytes || btoa(png) !== value || !png.startsWith(pngHeader) ||
      !png.endsWith('\0\0\0\0IEND\xaeB\x60\x82') || !png.includes('IDAT', 37)) return false;
  // Each dimension is a big-endian 32-bit integer, capped below 256.
  return [16,20].every(offset => png.startsWith('\0\0\0', offset) &&
    png.charCodeAt(offset + 3) > 0 && png.charCodeAt(offset + 3) <= emblemSize);
}

export function normalizeSeal(value) {
  if (typeof value?.text !== 'string' || !Object.hasOwn(sealShapes, value.shape) || !Object.hasOwn(sealColors, value.color)) return null;
  const text = value.text.replace(/\p{White_Space}+/gu, ' ').replace(/^ | $/g, '');
  if (!text || limitSealText(text) !== text) return null;
  const {shape, color, emblemPNG} = value;
  if (emblemPNG == null) return {text, shape, color};
  // The toolbar checks the same seal on every keystroke.
  if (checkedEmblems.get(value) !== emblemPNG) {
    if (!validEmblem(emblemPNG)) return null;
    checkedEmblems.set(value, emblemPNG);
  }
  return {text:defaultSeal.text, shape, color, emblemPNG};
}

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

// Render the same gold impression as the native desk. Keep transparent
// silhouettes, knock out white backgrounds and feather the edges of photos.
function imprint({data, width, height}) {
  const light = i => (data[i] * .2126 + data[i+1] * .7152 + data[i+2] * .0722) / 255;
  let alpha = 0, tone = 0, edgeAlpha = 0, edgeTone = 0, edges = 0;
  for (let i = 0; i < data.length; i += 4) {
    const a = data[i+3] / 255, l = light(i) * a, pixel = i / 4;
    alpha += a; tone += l;
    if (pixel < width || pixel >= width * (height - 1) || pixel % width === 0 || pixel % width === width - 1) {
      edgeAlpha += a; edgeTone += l; edges++;
    }
  }
  if (!alpha) throw new Error('This image is transparent. Choose a visible design.');
  const transparent = edgeAlpha / edges < .9;
  const edge = edgeAlpha ? edgeTone / edgeAlpha : 0;
  const invert = transparent ? tone / alpha <= .5 : edge > .8;
  const feather = !transparent && edge >= .15 && edge <= .8;
  let strongest = 0;
  for (let i = 0; i < data.length; i += 4) {
    let strength = invert ? 1 - light(i) : light(i);
    if (transparent) strength = .5 + strength * .5;
    if (feather) {
      const x = (i / 4 % width + .5) * 2 / width - 1;
      const y = (Math.floor(i / 4 / width) + .5) * 2 / height - 1;
      strength *= Math.max(0, Math.min(1, (1 - Math.hypot(x,y)) * 10));
    }
    data[i] = 241; data[i+1] = 218; data[i+2] = 187;
    const opacity = data[i+3] * strength;
    data[i+3] = Math.round(opacity);
    strongest = Math.max(strongest, opacity);
  }
  if (!transparent && strongest < 255 * .05) {
    for (let i = 3; i < data.length; i += 4) data[i] = 255;
  }
}

export async function readEmblem(file) {
  if (file.size > 10 * 1024 * 1024) throw new Error('Choose an image up to 10 MB.');
  const invalid = new Error('Choose a readable PNG or JPEG image.');
  const pixels = sourcePixels(new Uint8Array(await file.arrayBuffer()));
  if (!pixels) throw invalid;
  if (pixels > 50000000) throw new Error('Choose an image up to 50 megapixels.');
  const image = new Image();
  image.src = URL.createObjectURL(file);
  try {
    try { await image.decode(); } catch { throw invalid; }
    const {naturalWidth:width, naturalHeight:height} = image;
    const scale = Math.min(1, emblemSize / Math.max(width, height));
    const canvas = document.createElement('canvas');
    canvas.width = Math.max(1, Math.round(width * scale));
    canvas.height = Math.max(1, Math.round(height * scale));
    const context = canvas.getContext('2d');
    context.imageSmoothingQuality = 'high';
    context.drawImage(image, 0, 0, canvas.width, canvas.height);
    const mark = context.getImageData(0, 0, canvas.width, canvas.height);
    imprint(mark);
    context.putImageData(mark, 0, 0);
    const encoded = canvas.toDataURL('image/png').split(',')[1];
    if (!validEmblem(encoded)) throw invalid;
    return encoded;
  } finally {
    URL.revokeObjectURL(image.src);
  }
}

export function drawSeal(seal) {
  const stamp = document.createElement('div');
  stamp.className = 'ink-seal';
  stamp.dataset.shape = seal.shape;
  stamp.dataset.color = seal.color;
  stamp.setAttribute('role', 'img');
  const label = seal.emblemPNG ? 'with personal emblem' : seal.text;
  stamp.setAttribute('aria-label', [sealColors[seal.color], sealShapes[seal.shape].toLowerCase(), 'seal', label].join(' '));
  if (seal.emblemPNG) {
    const emblem = document.createElement('img');
    emblem.className = 'ink-seal-emblem';
    emblem.alt = '';
    emblem.draggable = false;
    emblem.src = 'data:image/png;base64,' + seal.emblemPNG;
    stamp.append(emblem);
    return stamp;
  }
  if (!seal.text) return stamp;
  const impression = document.createElement('span');
  impression.className = 'ink-seal-impression';
  impression.dir = 'auto';
  impression.textContent = seal.text;
  const count = Array.from(graphemes.segment(seal.text)).length;
  impression.style.fontSize = (count <= 3 ? 26 : count <= 9 ? 16 : count <= 16 ? 13 : 11) + 'px';
  stamp.append(impression);
  return stamp;
}
