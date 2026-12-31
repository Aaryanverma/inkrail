import {emblemSize, sealTextLimit, validEmblem} from './letter-images.js';
import {readLocalImage} from './image-input.js';
import {drawInscription} from './seal-lettering.js';

const graphemes = new Intl.Segmenter();
export const sealShapes = {round:'Round', oval:'Oval', scalloped:'Scalloped'};
export const sealColors = {oxblood:'Oxblood', forest:'Forest', navy:'Navy', plum:'Plum'};
export const defaultSeal = Object.freeze({text:'Sealed', shape:'round', color:'oxblood'});
export {sealTextLimit};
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
  return readLocalImage(file, image => {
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
    if (!validEmblem(encoded)) throw new Error('Choose a readable PNG or JPEG image.');
    return encoded;
  });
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
  const impression = document.createElement('canvas');
  impression.className = 'ink-seal-impression';
  drawInscription(impression, seal);
  stamp.append(impression);
  return stamp;
}
