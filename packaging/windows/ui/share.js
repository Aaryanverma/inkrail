// Shared by the desktop webviews and GitHub Pages. Keep the wire format in
// sync with the macOS exporter. The fragment is never sent to the web host.
export const readerURL = 'https://aaryanverma.github.io/inkrail/reader/';
export const safeLength = 2000;
export const maxLength = 1_900_000;
export const maxBytes = 16 * 1024 * 1024;

function base64url(bytes) {
  // Stay below the WebKit limit on arguments, even for eight photos.
  let binary = '';
  for (let i = 0; i < bytes.length; i += 16384) {
    binary += String.fromCharCode(...bytes.subarray(i, i + 16384));
  }
  return btoa(binary).replaceAll('+', '-').replaceAll('/', '_').replace(/=+$/, '');
}

export async function passwordKey(password, salt, usage) {
  if (!globalThis.crypto?.subtle) throw new Error('Use a current browser with secure encryption support.');
  if (typeof password !== 'string' || !password) throw new Error('Enter a password for this letter.');
  const secret = new TextEncoder().encode(password);
  let material;
  try {
    material = await crypto.subtle.importKey('raw', secret, 'PBKDF2', false, ['deriveKey']);
  } finally {
    secret.fill(0);
  }
  return crypto.subtle.deriveKey(
    {name:'PBKDF2', hash:'SHA-256', iterations:600000, salt}, material,
    {name:'AES-GCM', length:256}, false, [usage]
  );
}

export async function encodeLetter(data, password = null) {
  if (!globalThis.CompressionStream) {
    throw new Error('This browser can’t make a link. Export the HTML file and open it in a current browser at ' + readerURL);
  }
  const json = new Blob([JSON.stringify(data)]);
  if (json.size > maxBytes) throw new Error('This letter is too large to share. Keep the original HTML export.');
  const stream = json.stream().pipeThrough(new CompressionStream('gzip'));
  const compressed = await new Response(stream).arrayBuffer();
  if (password === null) return 'v1.' + base64url(new Uint8Array(compressed));

  const salt = crypto.getRandomValues(new Uint8Array(16));
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const key = await passwordKey(password, salt, 'encrypt');
  const ciphertext = await crypto.subtle.encrypt({name:'AES-GCM', iv}, key, compressed);
  const sealed = new Uint8Array(28 + ciphertext.byteLength);
  sealed.set(salt);
  sealed.set(iv, 16);
  sealed.set(new Uint8Array(ciphertext), 28);
  return 'p1.' + base64url(sealed);
}
