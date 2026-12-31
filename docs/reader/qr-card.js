import {readerURL, safeLength} from './share.js';
import {asset} from './letter-template.js';
import {drawInscription} from './seal-lettering.js';
import {validEmblem} from './letter-images.js';
import {embedLetter} from './qr-data.js';
import {encode} from './vendor/uqr/uqr.js';

const waxWidth = 556, waxHeight = 445;

export function cardTarget(fragment, base = readerURL) {
  // Both parts of the URL are ASCII. Stay below the medium-correction QR
  // capacity and never include a partial letter when the full link won't fit.
  const direct = base.length + 1 + fragment.length <= safeLength;
  return {direct, url:base + '#' + (direct ? fragment : 'card')};
}

// A local blob keeps the canvas readable in custom-scheme desktop webviews.
async function artwork(name) {
  const image = new Image();
  image.src = URL.createObjectURL(await (await asset(name)).blob());
  try {
    await image.decode();
    return image;
  } finally {
    URL.revokeObjectURL(image.src);
  }
}

async function drawSeal(ctx, wax, seal) {
  const {shape, emblemPNG} = seal;
  const oval = shape === 'oval';
  ctx.save();
  ctx.translate(1024, 1104);
  ctx.rotate(Math.PI / 60);
  ctx.shadowColor = '#48342455';
  ctx.shadowOffsetX = 3;
  ctx.shadowOffsetY = 11;
  ctx.shadowBlur = 12;
  ctx.drawImage(wax, -waxWidth / 2, -waxHeight / 2, waxWidth, waxHeight);
  if (emblemPNG) {
    const emblem = new Image();
    emblem.src = 'data:image/png;base64,' + emblemPNG;
    await emblem.decode();
    const scale = waxWidth / 120 * Math.min((oval ? 65 : 50) / emblem.naturalWidth, (oval ? 40 : 50) / emblem.naturalHeight);
    const w = emblem.naturalWidth * scale, h = emblem.naturalHeight * scale;
    ctx.globalAlpha = .85;
    ctx.shadowColor = '#0009';
    ctx.shadowOffsetX = -1.5;
    ctx.shadowOffsetY = -3;
    ctx.shadowBlur = 1.5;
    ctx.drawImage(emblem, -w / 2, -h / 2 - waxHeight * 2.9 / 96, w, h);
  } else {
    const mark = await drawInscription(document.createElement('canvas'), seal);
    ctx.shadowColor = 'transparent';
    ctx.drawImage(mark, -waxWidth / 2, -waxHeight / 2, waxWidth, waxHeight);
  }
  ctx.restore();
}

function drawQR(ctx, url, direct) {
  const {size, data} = encode(url, {border:0, ecc:'M'});
  // Match LetterQRCard.swift. Center the sharp grid below the heading, with
  // four blank modules on every side. The densest direct link uses 169
  // modules, so reserve 6 × (169 + 8) pixels even at the 2,000-byte limit.
  const step = Math.floor((direct ? 1062 : 920) / (size + 8));
  const left = Math.floor((ctx.canvas.width - size * step) / 2);
  const top = Math.floor((2 * 2144 - size * step) / 2);
  ctx.fillStyle = '#142c22';
  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      if (data[y][x]) ctx.fillRect(left + x * step, top + y * step, step, step);
    }
  }
}

export async function makeQRCard(fragment, seal, base = readerURL) {
  const {shape, color, text, emblemPNG} = seal ?? {};
  if (!['round','oval','scalloped'].includes(shape) || !['oxblood','forest','navy','plum'].includes(color) ||
      typeof text !== 'string' || !text.trim() || text.length > 4096 || (emblemPNG != null && !validEmblem(emblemPNG))) {
    throw new Error('Choose a valid seal to create the QR card.');
  }
  const {direct, url} = cardTarget(fragment, base);
  const [art, wax] = await Promise.all([
    artwork('ReaderCard-' + (direct ? 'direct' : 'file') + '.png'),
    artwork('letter-seal-' + shape + '-' + color + '.png')
  ]);
  const canvas = document.createElement('canvas');
  canvas.width = 2048;
  canvas.height = 3072;
  const ctx = canvas.getContext('2d');
  ctx.imageSmoothingQuality = 'high';
  ctx.drawImage(art, 0, 0, canvas.width, canvas.height);
  await drawSeal(ctx, wax, seal);
  drawQR(ctx, url, direct);
  const image = await new Promise(resolve => canvas.toBlob(resolve, 'image/png'));
  canvas.width = 0; // Release the large drawing surface before embedding the packet.
  if (!image) throw new Error('Couldn’t draw the QR card.');
  const bytes = embedLetter(new Uint8Array(await image.arrayBuffer()), fragment);
  return {png:new Blob([bytes], {type:'image/png'}), direct};
}
