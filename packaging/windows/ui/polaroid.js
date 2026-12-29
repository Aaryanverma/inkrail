import {hasLetterText} from './seal.js';

export const maximumCount = 8;
export const maximumBytes = 256 * 1024;
export const maximumDimension = 640;
export const maximumCaptionLength = 32;
const graphemes = new Intl.Segmenter();
const checked = new WeakMap();

function normalizedCaption(value) {
  const text = value.replace(/\p{White_Space}+/gu, ' ').replace(/^ | $/g, '');
  let count = 0;
  for (const {index} of graphemes.segment(text)) {
    if (count++ === maximumCaptionLength) return text.slice(0, index).replace(/ $/, '');
  }
  return text;
}

// Match Polaroid.swift. Check the JPEG frame before giving a saved photo
// to an image decoder or embedding its base64 bytes in HTML.
function validJPEG(value) {
  if (typeof value !== 'string' || value.length > Math.ceil(maximumBytes / 3) * 4) return false;
  let data;
  try { data = atob(value); } catch { return false; }
  if (data.length > maximumBytes || btoa(data) !== value ||
      !data.startsWith('\xff\xd8') || !data.endsWith('\xff\xd9')) return false;
  const word = i => data.charCodeAt(i) * 256 + data.charCodeAt(i + 1);
  let i = 2, frame = false;
  while (i + 4 < data.length && data.charCodeAt(i) === 0xff) {
    while (data.charCodeAt(i) === 0xff) i++;
    if (i + 3 > data.length) return false;
    const marker = data.charCodeAt(i++), length = word(i);
    if (length < 2 || i + length > data.length - 2) return false;
    if (marker === 0xda) return frame && length >= 8 && i + length < data.length - 2;
    if (marker >= 0xc0 && marker <= 0xcf && ![0xc4, 0xc8, 0xcc].includes(marker)) {
      const height = word(i + 3);
      if (frame || length < 11 || !height || height > maximumDimension || height !== word(i + 5)) return false;
      frame = true;
    }
    i += length;
  }
  return false;
}

// The desk joins sheets on every keystroke. Remember validation while the
// photo lives in the editor or its undo history, including renumbered copies.
export function photoOnSheet(photo, sheet) {
  if (photo.sheet === sheet) return photo;
  const copy = {...photo, sheet};
  if (checked.get(photo) === photo.jpeg) checked.set(copy, photo.jpeg);
  return copy;
}

export function normalizePolaroids(value, sheetCount = Infinity) {
  if (!Array.isArray(value)) return [];
  const result = [];
  for (const photo of value.slice(0, maximumCount)) {
    const {sheet, jpeg, caption = ''} = photo ?? {};
    if (!Number.isSafeInteger(sheet) || sheet < 0 || sheet >= sheetCount ||
        typeof caption !== 'string' || typeof jpeg !== 'string') continue;
    if (checked.get(photo) !== jpeg) {
      if (!validJPEG(jpeg)) continue;
      checked.set(photo, jpeg);
    }
    const clean = {sheet, jpeg, caption:normalizedCaption(caption)};
    checked.set(clean, jpeg);
    result.push(clean);
  }
  return result.sort((a,b) => a.sheet - b.sheet);
}

export function hasLetterContent(page) {
  const text = typeof page?.text === 'string' ? page.text : '';
  return hasLetterText(text) || normalizePolaroids(page?.polaroids, text.split('\f').length).length > 0;
}

// Keep JPEGs on the desk for undo and export. Across the native bridge we can
// reuse the hashes acknowledged by the last successful save of this letter.
export function createLetterSaver(save) {
  const hashes = new Map();
  let savedID;
  return async letter => {
    const photos = letter.polaroids ?? [];
    let usedReferences = false;
    const polaroids = photos.map(photo => {
      const sha256 = letter.id === savedID && hashes.get(photo.jpeg);
      if (!sha256) return photo;
      usedReferences = true;
      return {sheet:photo.sheet, sha256, caption:photo.caption};
    });

    let reply = await save(usedReferences ? {...letter, polaroids} : letter);
    // The file may have disappeared since the previous save. Only retry a
    // request for photo data, never a failed or conflicting letter write.
    if (usedReferences && reply?.needPhotoData) reply = await save(letter);
    if (reply?.needPhotoData) throw Error('A saved photo is unavailable.');

    hashes.clear();
    savedID = letter.id;
    if (Array.isArray(reply) && reply.length === photos.length) {
      photos.forEach(({jpeg}, i) => {
        if (/^[0-9a-f]{64}$/.test(reply[i])) hashes.set(jpeg, reply[i]);
      });
    }
  };
}
