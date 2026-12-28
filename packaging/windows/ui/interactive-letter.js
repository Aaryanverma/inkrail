import {defaults} from './defaults.js';
import {embossOpacity, embossPath} from './desk.js';
import {typeface, fontStack, fontFaceCSS} from './writing-fonts.js';
import {emphasis, formattedParagraphs, letterSheets} from './markdown.js';
import {hasLetterText, normalizeSeal} from './seal.js';

export const letterEffects = Object.freeze({
  none: 'None', butterflies: 'Butterflies', poppers: 'Party poppers',
  snow: 'Christmas snow', fireworks: 'New Year fireworks'
});

// Wrap from the innermost tag out, in the same order as the Mac exporter.
const inlineTags = [
  [emphasis.code, 'code'], [emphasis.strikethrough, 'del'], [emphasis.underline, 'u'],
  [emphasis.italic, 'em'], [emphasis.bold, 'strong']
];

function escapeText(text) {
  return text.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
}

function letterBody(page) {
  // The template opens the first sheet and places one signature on the last.
  return letterSheets(page).map((sheet, index) => {
    const next = index ? `</section><section class="sheet" aria-label="Page ${index + 1}">` : '';
    return `${next}
<span class="margin left" aria-hidden="true"></span><span class="margin right" aria-hidden="true"></span><span class="emboss" aria-hidden="true"><span></span></span>
<div class="writing">${writing(sheet)}</div>`;
  }).join('\n');
}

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

async function embeddedFontCSS(id, body) {
  const font = typeface(id);
  // The renderer escapes the author's text. Only real formatting creates tags.
  const bold = body.includes('<strong>') || /<h[1-6] /.test(body);
  const italic = body.includes('<em>');
  const faces = font.faces.filter(face => (!face.italic || italic) && (face.weight !== 700 || bold));
  const notice = font.family.replaceAll(' ', '') + '-OFL.txt';
  const [license, ...rules] = await Promise.all([
    asset(notice).then(response => response.text()),
    ...faces.map(async face => {
      const bytes = await base64Asset(face.file.replace(/\.ttf$/, '.woff2'));
      return fontFaceCSS(font, face, 'data:font/woff2;base64,' + bytes, 'woff2');
    })
  ]);
  // Match editor.css so WebKit spaces typed and joined strokes the same way.
  const shaping = font.generic === 'cursive'
    ? 'font-kerning:normal;font-variant-ligatures:normal;text-rendering:optimizeLegibility'
    : 'font-variant-ligatures:none;text-rendering:optimizeSpeed';
  return `/* ${license.replaceAll('*/', '* /').replaceAll('<', '&lt;')} */
${rules.join('\n')}
.writing{${shaping}}
:root{--font:${fontStack(font)};--weight:${font.weight ?? 400};--stretch:${font.stretch ?? 'normal'}}`;
}

function prepareLetter(page, seal) {
  // Validate the shape and color before using them to select a single wax image.
  const imprint = normalizeSeal(seal);
  if (!imprint || !hasLetterText(page.text)) throw new Error('Add writing and choose a seal to export this letter.');
  return {body: letterBody(page), imprint};
}

export function interactiveLetterHTML(template, page, settings, seal, assets, effect) {
  return renderLetter(template, prepareLetter(page, seal), settings, assets, effect);
}

function renderLetter(template, {body, imprint}, settings, {wax, grain, makerMark, opening, fontCSS, preview}, effect) {
  const {paper, ribbon, writingFont, fontSize, wideMargins, paperTexture, textureStrength,
    paperEmbossing, embossingDepth, marginStyle, inkStrength} = settings;
  const opacity = paperEmbossing === 'none' ? 0 : embossOpacity(embossingDepth);
  // The signature and both halves of the wax share one PNG, even without scripts.
  const {text, shape, color, emblemPNG} = imprint;
  const payload = JSON.stringify({seal: {text, shape, color}, paper, ribbon, writingFont, fontSize, wideMargins,
    paperTexture, textureStrength, paperEmbossing, embossingDepth, marginStyle, inkStrength})
    .replaceAll('<', '\\u003c').replaceAll('>', '\\u003e').replaceAll('&', '\\u0026');
  // File previews can block scripts. Use enum identifiers and validated base64 in attributes.
  const id = value => typeof value === 'string' && /^[A-Za-z]+$/.test(value) ? value : '';
  const number = (value, fallback) => Number.isFinite(value) ? value : fallback;
  const count = Array.from(text).length;
  const slots = {
    BODY: body, PAYLOAD: payload, WAX: wax, GRAIN: grain, OPENING: opening, PREVIEW: preview,
    EFFECT: Object.keys(letterEffects).includes(effect) ? effect : 'none',
    FONT_CSS: fontCSS ?? '',
    EMBLEM: emblemPNG ? `url("data:image/png;base64,${emblemPNG}")` : 'none',
    MARK: emblemPNG ? '<span class="emblem"></span>' : `<span class="imprint"><span dir="auto">${escapeText(text)}</span></span>`,
    INSCRIPTION: emblemPNG ? 'Personal emblem' : escapeText(text),
    PAPER: id(paper), RIBBON: id(ribbon), FONT: id(writingFont), TEXTURE: id(paperTexture),
    EMBOSS: opacity ? id(paperEmbossing) : 'none', MARGIN: id(marginStyle), WIDE: wideMargins !== false,
    WAX_COLOR: color, WAX_SHAPE: shape,
    SIZE: number(fontSize, defaults.fontSize), INK_STRENGTH: number(inkStrength, defaults.inkStrength),
    TEXTURE_STRENGTH: number(textureStrength, defaults.textureStrength),
    EMBOSS_OPACITY: opacity, EMBOSS_PATH: opacity ? embossPath(paperEmbossing) : '',
    MAKER_MARK: paperEmbossing === 'makerMark' && opacity && makerMark ? `url("data:image/png;base64,${makerMark}")` : 'none',
    SEAL_SIZE: count <= 3 ? .19 : count < 9 ? .125 : count < 15 ? .107 : .086
  };
  // Only scan the template. The same slot can appear several times, and a
  // writer can put literal tokens in the letter or seal.
  const missing = new Set(Object.keys(slots));
  const html = template.replace(/__INKRAIL_([A-Z_]+)__/g, (token, key) => {
    if (!Object.hasOwn(slots, key) || slots[key] == null) throw new Error(`The letter template cannot fill ${token}.`);
    missing.delete(key);
    return slots[key];
  });
  if (missing.size) throw new Error('The letter template is incomplete.');
  return html;
}

async function asset(name) {
  const response = await fetch(new URL('./assets/' + name, import.meta.url));
  if (!response.ok) throw new Error('Could not load ' + name + ' from Inkrail’s installation.');
  return response;
}

function base64Blob(blob) {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onerror = () => reject(reader.error);
    reader.onload = () => resolve(reader.result.slice(reader.result.indexOf(',') + 1));
    reader.readAsDataURL(blob);
  });
}

async function base64Asset(name) {
  return base64Blob(await (await asset(name)).blob());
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

export async function makeInteractiveLetter(page, settings, seal, password = null, effect) {
  const letter = prepareLetter(page, seal);
  const {shape, color} = letter.imprint;
  const [template, wax, grain, makerMark, opening, fontCSS, preview] = await Promise.all([
    asset('InteractiveLetter.html').then(response => response.text()),
    base64Asset(`letter-seal-${shape}-${color}.png`), base64Asset('paper-grain.webp'),
    settings.paperEmbossing === 'makerMark' && embossOpacity(settings.embossingDepth) ? base64Asset('maker-mark.png') : null,
    base64Asset('letter-opening.mp3'),
    embeddedFontCSS(settings.writingFont, letter.body),
    effect !== 'none' && Object.keys(letterEffects).includes(effect)
      ? asset(`LetterEffect-${effect}.html`).then(response => response.text()) : ''
  ]);
  const html = renderLetter(template, letter, settings, {wax, grain, makerMark, opening, fontCSS, preview}, effect);
  if (password === null) return html;
  const lock = await asset('ProtectedInteractiveLetter.html');
  return protectInteractiveLetter(await lock.text(), html, password);
}
