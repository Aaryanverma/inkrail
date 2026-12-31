// The visible QR and the original PNG both work as entry points. A single
// standard PNG tEXt chunk carries the same ASCII data as an .inkrail file.
const signature = [137,80,78,71,13,10,26,10];
const encoder = new TextEncoder();
const keyword = encoder.encode('Inkrail\0');
const prefix = 'inkrail:';
const limit = 32 * 1024 * 1024;
const invalid = 'This card is damaged. Ask for the original PNG or an .inkrail file.';

export function isPNG(bytes) {
  return signature.every((byte, i) => byte === bytes[i]);
}

const table = Uint32Array.from({length:256}, (_, value) => {
  for (let i = 0; i < 8; i++) value = (value >>> 1) ^ (value & 1 ? 0xedb88320 : 0);
  return value;
});

function crc32(bytes) {
  let crc = 0xffffffff;
  for (const byte of bytes) crc = (crc >>> 8) ^ table[(crc ^ byte) & 255];
  return (crc ^ 0xffffffff) >>> 0;
}

function validate(fragment) {
  if (typeof fragment !== 'string' || !/^[vp]1\.[A-Za-z0-9_-]+$/.test(fragment)) throw new Error(invalid);
  return fragment;
}

// Skip pixel data completely. Even when reading an untrusted PNG, the only
// bytes that go to the letter parser are a bounded, checked Inkrail entry.
function inspect(bytes) {
  if (!isPNG(bytes) || bytes.length > limit) throw new Error(invalid);
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  let fragment;
  let pixels = false;
  for (let pos = signature.length; pos + 12 <= bytes.length;) {
    const length = view.getUint32(pos);
    const end = pos + 8 + length;
    if (end + 4 > bytes.length) throw new Error(invalid);
    const type = String.fromCharCode(...bytes.subarray(pos + 4, pos + 8));
    if (pos === 8 && (type !== 'IHDR' || length !== 13)) throw new Error(invalid);
    if (type === 'IDAT') pixels = true;
    if (type === 'tEXt' && length >= keyword.length && keyword.every((byte,i) => bytes[pos+8+i] === byte)) {
      if (fragment || view.getUint32(end) !== crc32(bytes.subarray(pos + 4, end))) throw new Error(invalid);
      const packet = new TextDecoder().decode(bytes.subarray(pos + 8 + keyword.length, end));
      if (!packet.startsWith(prefix)) throw new Error(invalid);
      fragment = validate(packet.slice(prefix.length));
    }
    if (type === 'IEND') {
      if (length || !pixels || end + 4 !== bytes.length) throw new Error(invalid);
      return {pos, fragment};
    }
    pos = end + 4;
  }
  throw new Error(invalid);
}

export function extractLetter(bytes) {
  const {fragment} = inspect(bytes);
  if (!fragment) throw new Error('No letter data found. Ask for the original PNG sent as a file. Screenshots and compressed photos can lose the letter.');
  return fragment;
}

export function embedLetter(bytes, fragment) {
  const {pos, fragment:existing} = inspect(bytes);
  if (existing) throw new Error(invalid);
  const length = keyword.length + prefix.length + validate(fragment).length;
  if (bytes.length + length + 12 > limit) throw new Error('This letter is too large for a QR card. Save the .inkrail file instead.');
  const card = new Uint8Array(bytes.length + length + 12);
  const view = new DataView(card.buffer);
  card.set(bytes.subarray(0, pos));
  view.setUint32(pos, length);
  card.set(encoder.encode('tEXt'), pos + 4);
  card.set(keyword, pos + 8);
  card.set(encoder.encode(prefix + fragment), pos + 8 + keyword.length);
  const end = pos + 8 + length;
  view.setUint32(end, crc32(card.subarray(pos + 4, end)));
  card.set(bytes.subarray(pos), end + 4);
  return card;
}
