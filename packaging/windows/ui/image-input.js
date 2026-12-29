export const pngHeader = '\x89PNG\r\n\x1a\n\0\0\0\rIHDR';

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

// Share source limits and orientation-aware decoding for emblems and photos.
export async function readLocalImage(file, render) {
  if (file.size > 10 * 1024 * 1024) throw new Error('Choose an image up to 10 MB.');
  const invalid = new Error('Choose a readable PNG or JPEG image.');
  const pixels = sourcePixels(new Uint8Array(await file.arrayBuffer()));
  if (!pixels) throw invalid;
  if (pixels > 50000000) throw new Error('Choose an image up to 50 megapixels.');
  const image = new Image();
  image.src = URL.createObjectURL(file);
  try {
    try { await image.decode(); } catch { throw invalid; }
    return render(image);
  } finally {
    URL.revokeObjectURL(image.src);
  }
}
