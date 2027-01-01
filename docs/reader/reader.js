import {parseLetter, renderLetter} from './letter.js';
import {encodeLetter, maxLength, safeLength} from './share.js';
import {decryptPacket, encryptedExport, fileLimit, readPacket, unpack} from './packet.js';
import {readerCover} from './cover.js';
import {extractLetter, isPNG} from './qr-data.js';

const element = id => document.getElementById(id);
const base = new URL('./', location.href).href;
const sharing = element('sharing');
const link = element('link');
const error = element('error');
const file = element('file');
const invalidLink = 'This link may be incomplete. Ask for the full link or an .inkrail file.';
const invalidFile = 'Choose an Inkrail interactive HTML export, original PNG card or .inkrail file.';
const unavailable = 'Couldn’t load the letter’s artwork. Check your connection and try again.';
let active;

function reset(card = false) {
  active?.attempt?.close();
  active?.frame?.remove();
  active = null;
  document.querySelector('dialog[open]')?.close();
  document.body.classList.remove('reading');
  for (const id of ['loading', 'error', 'share', 'letter-nav']) element(id).hidden = true;
  element('welcome').hidden = element('welcome-nav').hidden = false;
  element('intro').hidden = card;
  element('card-intro').hidden = !card;
  element('choose-label').textContent = card ? 'Choose the PNG card' : 'Choose a letter';
}

function fail(session, message) {
  if (session !== active) return;
  reset();
  history.replaceState(null, '', base);
  error.textContent = message;
  error.hidden = false;
  element('choose').focus();
}

function leave() {
  history.replaceState(null, '', base);
  reset();
  element('choose').focus();
}

async function getText(path) {
  const response = await fetch(path, {credentials:'omit'});
  if (!response.ok) throw new Error('Missing reader asset.');
  return response.text();
}

// The public demo card points to #sample. Recognize that exact PNG locally
// so a renamed download works, while other cards still need their own data.
async function isSampleCard(bytes) {
  if (bytes.length !== 440457 || !window.crypto?.subtle) return false;
  const digest = new Uint8Array(await window.crypto.subtle.digest('SHA-256', bytes));
  return Array.from(digest, byte => byte.toString(16).padStart(2, '0')).join('') ===
    'e8ee4c0abb27f2fde0196ba01514b99607d556c543171ed33d63823821393d61';
}

function showFrame(session, html) {
  if (session !== active) return;
  const frame = document.createElement('iframe');
  frame.title = 'Interactive letter';
  // The password dialog needs a submit event. Both templates forbid form
  // destinations with CSP. The frame has no same-origin or top navigation.
  frame.sandbox = 'allow-scripts allow-forms allow-popups';
  frame.referrerPolicy = 'no-referrer';
  frame.srcdoc = html;
  session.frame = frame;
  element('loading').hidden = true;
  document.body.append(frame);
  frame.focus();
}

async function prepare(session, data, password = null) {
  // Never pass file contents to srcdoc, including after authentication.
  // Sandboxed frames block the autofocus attribute. showModal() already
  // focuses the first control in the photo viewer.
  const html = (await renderLetter(data)).replace('aria-label="Close" autofocus>', 'aria-label="Close">');
  if (session !== active) return;
  // renderLetter validated the imprint. Keep only the fields needed to draw
  // a card, including when the original fragment remains password-protected.
  const {text, shape, color} = data.settings.seal;
  const seal = {text, shape, color, emblemPNG:data.emblemPNG};
  // Reuse an existing link verbatim. When converting an older protected
  // HTML export, immediately re-seal its compact copy with the same password.
  let {fragment} = session;
  let shareError;
  if (!fragment) {
    try {
      fragment = await encodeLetter(data, password);
    } catch {
      // A missing compression API must not prevent reading an HTML export.
      shareError = 'This browser couldn’t create a link. Try the original file in a current browser.';
    }
  }
  return {html, share:{seal, fragment, shareError}};
}

function enableSharing(session, share) {
  if (session !== active) return;
  Object.assign(session, share);
  element('share').hidden = false;
}

async function open({source, fragment, sample = false}) {
  reset();
  const session = active = {fragment, sample};
  document.body.classList.add('reading');
  element('welcome').hidden = element('welcome-nav').hidden = true;
  element('letter-nav').hidden = element('loading').hidden = false;
  let problem = source ? invalidFile : invalidLink;
  try {
    let html;
    if (source) {
      if (source.size > fileLimit) return fail(session, 'This file exceeds the 32 MiB reader limit. Open the original HTML directly in your browser.');
      const bytes = new Uint8Array(await source.arrayBuffer());
      if (isPNG(bytes)) {
        try {
          session.fragment = extractLetter(bytes);
        } catch (e) {
          if (!await isSampleCard(bytes)) return fail(session, e.message);
          if (session !== active) return;
          session.sample = true;
        }
      } else if (source.type === 'image/jpeg' || source.type === 'image/webp') {
        return fail(session, 'This image was saved in a different format. Ask for the original PNG card sent as a file or document.');
      } else {
        html = new TextDecoder('utf-8', {fatal:true}).decode(bytes);
        if (html.startsWith('inkrail:')) session.fragment = html.slice('inkrail:'.length).trim();
      }
    }
    if (session.sample) {
      problem = unavailable;
      html = await getText('../sunday-rain.html');
    }
    if (session !== active) return;
    if (session.fragment && !window.DecompressionStream) {
      return fail(session, 'Open this letter in a current browser that supports compressed links.');
    }
    const packet = session.fragment ? readPacket(session.fragment) : encryptedExport(html);
    if (packet?.ciphertext) {
      if (!window.crypto?.subtle) return fail(session, 'Open this private letter over HTTPS in a current browser.');
      session.locked = packet;
      problem = unavailable;
      const template = await getText('./assets/ProtectedInteractiveLetter.html');
      showFrame(session, readerCover(template, location.origin));
    } else {
      const data = packet ? await unpack(packet.compressed) : parseLetter(html);
      const prepared = await prepare(session, data);
      if (session !== active) return;
      showFrame(session, prepared.html);
      enableSharing(session, prepared.share);
    }
  } catch (e) {
    fail(session, e instanceof TypeError && /fetch|network|load failed/i.test(e.message) ? unavailable : problem);
  }
}

window.addEventListener('message', async event => {
  const session = active;
  const port = event.ports[0];
  if (!session?.locked || event.source !== session.frame?.contentWindow || event.origin !== 'null' ||
      event.data?.type !== 'inkrail:unlock' || !port || typeof event.data.password !== 'string') return;
  const packet = session.locked;
  session.attempt?.close();
  session.attempt = port;
  const current = () => session === active && session.attempt === port;
  let clear;
  try {
    clear = await decryptPacket(packet, event.data.password);
    if (!current()) return;
    const data = packet.html
      ? parseLetter(new TextDecoder('utf-8', {fatal:true}).decode(clear))
      : await unpack(clear);
    const prepared = await prepare(session, data, event.data.password);
    if (!current()) return;
    // Only the cover knows whether the user canceled during decryption or
    // rendering. A later attempt or a new letter invalidates this port.
    const {html, share} = prepared;
    port.onmessage = ({data:accepted}) => {
      port.close();
      if (!current()) return;
      session.attempt = null;
      if (accepted === true) enableSharing(session, share);
    };
    port.postMessage(html);
  } catch (e) {
    if (!current()) return;
    if (e.name === 'OperationError' && !clear) port.postMessage(null);
    else fail(session, clear && e instanceof TypeError ? unavailable : 'The private letter is damaged or incomplete. Ask the sender for another copy.');
    port.close();
    session.attempt = null;
  } finally {
    if (clear) new Uint8Array(clear).fill(0);
  }
});

function route() {
  const fragment = location.hash.slice(1);
  if (!fragment) reset();
  else if (fragment === 'card') reset(true);
  else if (fragment === 'sample') open({sample:true});
  else if (location.href.length > maxLength) fail(active, 'This link is too long. Ask the sender for an .inkrail file.');
  else open({fragment});
}

function choose(source) {
  if (!source) return;
  history.replaceState(null, '', base);
  open({source});
}

element('choose').onclick = () => file.click();
file.onchange = () => {
  choose(file.files[0]);
  file.value = '';
};
element('close-letter').onclick = leave;
element('help').onclick = () => element('guide').showModal();
document.querySelectorAll('.dismiss').forEach(button => button.onclick = () => button.closest('dialog').close());
window.addEventListener('dragover', event => {
  if (!event.dataTransfer.types.includes('Files')) return;
  event.preventDefault();
  if (!active) element('drop').hidden = false;
});
window.addEventListener('dragleave', event => {
  if (!event.relatedTarget) element('drop').hidden = true;
});
window.addEventListener('drop', event => {
  event.preventDefault();
  element('drop').hidden = true;
  if (!active) choose(event.dataTransfer.files[0]);
});

element('share').onclick = () => {
  if (!active?.seal) return;
  const {fragment, locked, shareError, sample} = active;
  element('file-share').hidden = !!shareError;
  if (shareError) {
    element('access').textContent = shareError;
    element('link-row').hidden = element('warning').hidden = true;
    element('feedback').textContent = '';
    sharing.showModal();
    return;
  }
  const url = base + '#' + (sample ? 'sample' : fragment);
  const tooLong = url.length > maxLength;
  element('access').textContent = locked
    ? 'The same password protects the letter in every format. QR cards show the seal. Send the password separately.'
    : 'Anyone with your link, card or file can read the letter. Share it only with people you trust.';
  // Even the hosted sample gets a self-contained card, like a personal letter.
  element('card-description').textContent = base.length + 1 + fragment.length <= safeLength
    ? 'Scan, then tap the seal.'
    : 'Send the whole letter inside a PNG file.';
  const warning = element('warning');
  warning.hidden = url.length <= safeLength;
  warning.textContent = tooLong
    ? 'This letter is too large for a link. Save a file below to keep every detail.'
    : 'This link is ' + url.length.toLocaleString() + ' characters long. Email and chat apps may cut it off. A file is more reliable.';
  element('link-row').hidden = tooLong;
  link.value = tooLong ? '' : url;
  element('save').href = URL.createObjectURL(new Blob(['inkrail:', fragment], {type:'application/octet-stream'}));
  element('feedback').textContent = '';
  sharing.showModal();
};

function releaseDownload(anchor) {
  if (anchor.hasAttribute('href')) URL.revokeObjectURL(anchor.href);
  anchor.removeAttribute('href');
}

function options() {
  sharing.classList.remove('preview');
  sharing.setAttribute('aria-labelledby', 'share-title');
  element('card-panel').hidden = true;
  element('options').hidden = false;
  element('card-image').removeAttribute('src');
  releaseDownload(element('download-card'));
}

element('back').onclick = () => {
  options();
  element('make-card').focus();
};

element('make-card').onclick = async () => {
  const session = active;
  const button = element('make-card');
  button.disabled = true;
  element('feedback').textContent = 'Drawing your card…';
  try {
    const {makeQRCard} = await import('./qr-card.js');
    const {direct, png} = await makeQRCard(session.fragment, session.seal, base);
    if (session !== active || !sharing.open) return;
    const url = URL.createObjectURL(png);
    element('card-image').src = url;
    element('download-card').href = url;
    element('card-title').textContent = direct ? 'Scan, then tap the seal' : 'Your QR card';
    element('card-instructions').textContent = direct
      ? 'The code holds the entire letter link. You can send the PNG, print it, or choose the original card in the reader.'
      : 'Send the original PNG as a file or document. The QR opens the reader, where the recipient chooses that PNG. A screenshot, printout or compressed photo can’t carry the full letter.';
    element('card-access').textContent = session.locked
      ? 'The seal is visible without the password. Send the letter’s password separately.'
      : 'Anyone with the card can read this letter.';
    element('feedback').textContent = '';
    element('options').hidden = true;
    element('card-panel').hidden = false;
    sharing.classList.add('preview');
    sharing.setAttribute('aria-labelledby', 'card-title');
    sharing.scrollTop = 0;
    element('download-card').focus({preventScroll:true});
  } catch {
    if (session === active) element('feedback').textContent = 'Couldn’t create the card. Try again or save the .inkrail file.';
  } finally {
    button.disabled = false;
  }
};

sharing.onclose = () => {
  options();
  releaseDownload(element('save'));
  link.value = '';
};
async function copy(value, message) {
  try {
    await navigator.clipboard.writeText(value);
    element('feedback').textContent = message;
  } catch {
    element('feedback').textContent = value === base ? base : 'Copy the selected link using your browser.';
    if (value !== base) link.select();
  }
}
link.onclick = () => link.select();
element('copy').onclick = () => copy(link.value, 'Letter link copied.');
element('address').onclick = () => copy(base, 'Reader address copied.');
window.addEventListener('hashchange', route);
window.addEventListener('pagehide', () => { if (active?.locked) reset(); });
window.addEventListener('pageshow', event => { if (event.persisted && !active) route(); });
route();
