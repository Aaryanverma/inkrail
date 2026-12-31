import {asset, base64Blob, buildLetter, escapeText, letterBody, letterEffects, renderLetter, stationery} from './letter-template.js';
import {emphasis, formattedParagraphs, letterSheets} from './markdown.js';
import {normalizeSeal} from './seal.js';
import {hasLetterContent, normalizePolaroids} from './polaroid.js';

export {letterEffects};

// Wrap from the innermost tag out, in the same order as the Mac exporter.
const inlineTags = [
  [emphasis.code, 'code'], [emphasis.strikethrough, 'del'], [emphasis.underline, 'u'],
  [emphasis.italic, 'em'], [emphasis.bold, 'strong']
];

function writing(page) {
  if (!page.text) return '';
  return Array.from(formattedParagraphs(page), ({prefix, literal, spans}) => {
    let tag = 'p', className = '';
    if (prefix?.kind === 'heading') tag = 'h' + prefix.level;
    else if (prefix?.kind === 'quote') tag = 'blockquote';
    else if (prefix?.kind === 'list') className = ' class="list-line"';
    else if (literal) className = ' class="literal-line"';

    const pieces = spans.map(({text, mask}) => {
      let content = escapeText(text);
      for (const [bit, name] of inlineTags) {
        if (mask & bit) content = '<' + name + '>' + content + '</' + name + '>';
      }
      return content;
    });
    return '<' + tag + className + ' dir="auto">' + (pieces.join('') || '<br>') + '</' + tag + '>\n';
  }).join('');
}

export function canFanPhotos(page) {
  return normalizePolaroids(page.polaroids, (page.text ?? '').split('\f').length).length > 1;
}

function prepareLetter(page, seal, fanPhotos) {
  // Validate the shape and color before using them to select a single wax image.
  const imprint = normalizeSeal(seal);
  if (!imprint || !hasLetterContent(page)) throw new Error('Add writing or a photo and choose a seal to export this letter.');
  // Count the same validated prints we put on paper, across every sheet.
  const sheets = letterSheets(page);
  const photoCount = sheets.reduce((sum, sheet) => sum + (sheet.polaroids?.length ?? 0), 0);
  return {body: letterBody(sheets, writing), imprint, hasPhotos: photoCount > 0, fanPhotos: fanPhotos === true && photoCount > 1};
}

// Version 1 of the reader payload omits all stock artwork, fonts and scripts.
export function interactiveLetterData(page, settings, seal, effect, fanPhotos = true) {
  const letter = prepareLetter(page, seal, fanPhotos);
  return {
    settings: stationery(settings, letter.imprint),
    body: letter.body,
    effect: Object.keys(letterEffects).includes(effect) ? effect : 'none',
    fanPhotos: letter.fanPhotos,
    emblemPNG: letter.imprint.emblemPNG
  };
}

export function interactiveLetterHTML(template, page, settings, seal, assets, effect, fanPhotos = true) {
  return renderLetter(template, prepareLetter(page, seal, fanPhotos), settings, assets, effect);
}

export async function protectInteractiveLetter(template, html, password) {
  if (typeof password !== 'string' || !password.length) throw new Error('Enter a password for this letter.');
  if (!crypto.subtle) throw new Error('This browser cannot encrypt the letter. Update the system web engine and try again.');
  const slot = '__INKRAIL_ENCRYPTED__';
  if (template.split(slot).length !== 2) throw new Error('The protected letter template is incomplete.');

  const utf8 = new TextEncoder();
  const salt = crypto.getRandomValues(new Uint8Array(16));
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const material = await crypto.subtle.importKey('raw', utf8.encode(password), 'PBKDF2', false, ['deriveKey']);
  const key = await crypto.subtle.deriveKey(
    {name: 'PBKDF2', hash: 'SHA-256', iterations: 600000, salt}, material,
    {name: 'AES-GCM', length: 256}, false, ['encrypt']
  );
  const encrypted = await crypto.subtle.encrypt({name: 'AES-GCM', iv, tagLength: 128}, key, utf8.encode(html));
  const payload = {
    version: 1, salt: btoa(String.fromCharCode(...salt)), iv: btoa(String.fromCharCode(...iv)),
    ciphertext: await base64Blob(new Blob([encrypted]))
  };
  return template.replace(slot, () => JSON.stringify(payload));
}

export async function makeInteractiveLetter(page, settings, seal, password = null, effect, fanPhotos = true) {
  const letter = prepareLetter(page, seal, fanPhotos);
  const html = await buildLetter(letter, settings, effect);
  if (password === null) return html;
  const lock = await asset('ProtectedInteractiveLetter.html');
  return protectInteractiveLetter(await lock.text(), html, password);
}
