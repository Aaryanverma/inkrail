import {maxBytes, passwordKey} from './share.js';

export const fileLimit = 32 * 1024 * 1024;

function bytes(base64) {
  if (typeof base64 !== 'string' || base64.length > fileLimit) throw new Error('Invalid encoding.');
  const binary = atob(base64);
  const result = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) result[i] = binary.charCodeAt(i);
  return result;
}

function protectedPacket(salt, iv, ciphertext, html) {
  if (salt.length !== 16 || iv.length !== 12 || ciphertext.length <= 16) throw new Error('Invalid envelope.');
  return {salt, iv, ciphertext, html};
}

// Local exports encrypt the whole HTML document. Only extract their JSON data
// block. The supplied document and scripts must never become a browsing context.
export function encryptedExport(source) {
  const marker = '<script type="application/json" id="encrypted-letter">';
  const index = source.indexOf(marker);
  if (index < 0) return null;
  const start = index + marker.length;
  const end = source.indexOf('</script>', start);
  if (end < 0) throw new Error('Incomplete envelope.');
  const {version, salt, iv, ciphertext} = JSON.parse(source.slice(start, end));
  if (version !== 1) throw new Error('Unknown envelope format.');
  return protectedPacket(bytes(salt), bytes(iv), bytes(ciphertext), true);
}

export function readPacket(fragment) {
  if (fragment.length > fileLimit || !/^[vp]1\.[A-Za-z0-9_-]+$/.test(fragment)) {
    throw new Error('Invalid letter link.');
  }
  const data = bytes(fragment.slice(3).replaceAll('-', '+').replaceAll('_', '/'));
  return fragment[0] === 'p'
    ? protectedPacket(data.subarray(0, 16), data.subarray(16, 28), data.subarray(28), false)
    : {compressed:data};
}

export async function decryptPacket({iv, salt, ciphertext}, password) {
  const key = await passwordKey(password, salt, 'decrypt');
  return crypto.subtle.decrypt({name:'AES-GCM', iv}, key, ciphertext);
}

export async function unpack(compressed) {
  const input = new Blob([compressed]).stream().pipeThrough(new DecompressionStream('gzip'));
  const reader = input.getReader();
  const chunks = [];
  let size = 0;
  // Never inflate a whole anonymous link into memory before checking its size.
  for (;;) {
    const {value, done} = await reader.read();
    if (done) break;
    size += value.byteLength;
    if (size > maxBytes) {
      await reader.cancel();
      throw new Error('Letter exceeds size limit.');
    }
    chunks.push(value);
  }
  const json = new TextDecoder('utf-8', {fatal:true}).decode(await new Blob(chunks).arrayBuffer());
  return JSON.parse(json);
}
