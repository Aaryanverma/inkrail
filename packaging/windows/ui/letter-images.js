export const pngHeader = '\x89PNG\r\n\x1a\n\0\0\0\rIHDR';
export const emblemSize = 192;
export const sealTextLimit = 24;
const emblemBytes = 128 * 1024;
export const maximumCount = 8;
export const maximumCaptionLength = 32;
export const maximumBytes = 256 * 1024;
export const maximumDimension = 640;

// Validate saved data before using it in an image URL or a Markdown attribute.
export function validEmblem(value) {
  if (typeof value !== 'string' || value.length > Math.ceil(emblemBytes / 3) * 4) return false;
  let png;
  try { png = atob(value); } catch { return false; }
  if (png.length < 57 || png.length > emblemBytes || btoa(png) !== value || !png.startsWith(pngHeader) ||
      !png.endsWith('\0\0\0\0IEND\xaeB\x60\x82') || !png.includes('IDAT', 37)) return false;
  // Each dimension is a big-endian 32-bit integer, capped below 256.
  return [16,20].every(offset => png.startsWith('\0\0\0', offset) &&
    png.charCodeAt(offset + 3) > 0 && png.charCodeAt(offset + 3) <= emblemSize);
}

// Match Polaroid.swift. Check the JPEG frame before giving a saved photo
// to an image decoder or embedding its base64 bytes in HTML.
export function validJPEG(value) {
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
