import {defaults} from './defaults.js';
import {embossOpacity, embossPath} from './emboss.js';
import {typeface, fontStack, fontFaceCSS} from './writing-fonts.js';

export const letterEffects = Object.freeze({
  none: 'None', butterflies: 'Butterflies', poppers: 'Party poppers',
  snow: 'Christmas snow', fireworks: 'New Year fireworks'
});

export function escapeText(text) {
  return text.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
}

export function letterBody(sheets, writing) {
  // The template opens the first sheet and places one signature on the last.
  return sheets.map((sheet, index) => {
    const next = index ? `</section><section class="sheet" aria-label="Page ${index + 1}">` : '';
    return `${next}
<span class="margin left" aria-hidden="true"></span><span class="margin right" aria-hidden="true"></span><span class="emboss" aria-hidden="true"><span></span></span>
<div class="writing">${writing(sheet)}</div>${polaroids(sheet.polaroids)}`;
  }).join('\n');
}

function polaroids(photos) {
  if (!photos?.length) return '';
  const prints = photos.map(({jpeg, caption}) => {
    const label = caption ? `<figcaption dir="auto">${escapeText(caption)}</figcaption>` : '';
    return `<figure><img alt="Polaroid" src="data:image/jpeg;base64,${jpeg}">${label}</figure>`;
  });
  return `<div class="polaroids">${prints.join('')}</div>`;
}

async function embeddedFaces(font, bold, italic) {
  const faces = font.faces.filter(face => (!face.italic || italic) && (face.weight !== 700 || bold));
  const notice = font.family.replaceAll(' ', '') + '-OFL.txt';
  const [license, ...rules] = await Promise.all([
    asset(notice).then(response => response.text()),
    ...faces.map(async face => {
      const bytes = await base64Asset(face.file);
      return fontFaceCSS(font, face, 'data:font/woff2;base64,' + bytes);
    })
  ]);
  return `/* ${license.replaceAll('*/', '* /').replaceAll('<', '&lt;')} */\n${rules.join('\n')}`;
}

// Mac exports prefer their local typeface, then fall back to the same
// portable faces as the other desks. Never copy CSS from an imported file.
function macFontCSS(id, font) {
  const local = {courier:'Courier', courierNew:'Courier New', menlo:'Menlo', monaco:'Monaco', georgia:'Georgia'};
  if (Object.hasOwn(local, id)) return `:root{--font:"${local[id]}",${fontStack(font)}}`;
  if (font.generic === 'cursive') return `:root{--font:${fontStack(font)}}`;
  const condensed = id === 'typewriterCondensed';
  const suffix = condensed ? '-Condensed' : id === 'typewriterLight' ? '-Light' : '';
  const stretch = font.stretch ?? 'normal', weight = font.weight ?? 400;
  return `@font-face{font-family:"Inkrail Local Typewriter";font-weight:${weight};font-stretch:${stretch};src:local("AmericanTypewriter${suffix}")}
@font-face{font-family:"Inkrail Local Typewriter";font-weight:700;font-stretch:${stretch};src:local("AmericanTypewriter-${condensed ? 'CondensedBold' : 'Bold'}")}
:root{--font:"Inkrail Local Typewriter",${fontStack(font)};--weight:${weight};--stretch:${stretch}}`;
}

async function embeddedFontCSS(id, body, mac, inscription) {
  const font = typeface(id);
  // The renderer escapes the author's text. Only real formatting creates tags.
  const bold = body.includes('<strong>') || /<h[1-6] /.test(body);
  const italic = body.includes('<em>');
  const faces = [embeddedFaces(font, bold, italic)];
  if (id !== 'caveat' && body.includes('<figcaption')) faces.push(embeddedFaces(typeface('caveat')));
  if (inscription) faces.push(embeddedFaces({
    family:'Cinzel Decorative', faces:[{file:'CinzelDecorative-Bold.woff2', weight:700}]
  }, true));
  const embedded = (await Promise.all(faces)).join('\n');
  if (mac) return embedded + '\n' + macFontCSS(id, font);
  // Match editor.css so WebKit spaces typed and joined strokes the same way.
  const shaping = font.generic === 'cursive'
    ? 'font-kerning:normal;font-variant-ligatures:normal;text-rendering:optimizeLegibility'
    : 'font-variant-ligatures:none;text-rendering:optimizeSpeed';
  return `${embedded}
.writing{${shaping}}
:root{--font:${fontStack(font)};--weight:${font.weight ?? 400};--stretch:${font.stretch ?? 'normal'}}`;
}

// Export only the appearance used by this letter. Preferences can contain
// other desk settings that should stay on the sender's computer.
export function stationery(settings, {text, shape, color}) {
  const {paper, ribbon, writingFont, fontSize, wideMargins, paperTexture, textureStrength,
    paperEmbossing, embossingDepth, marginStyle, inkStrength} = settings;
  return {seal: {text, shape, color}, paper, ribbon, writingFont, fontSize, wideMargins,
    paperTexture, textureStrength, paperEmbossing, embossingDepth, marginStyle, inkStrength};
}

// Script-free previews use a fraction of the wax width. Count Unicode scalars
// just like InteractiveLetterExport so both desks produce the same fallback.
function sealLetterSize(text) {
  let count = 0;
  for (const _ of text) if (++count > 20) break;
  if (count <= 3) return count <= 2 ? .22 : .16;
  if (count <= 10) return count <= 6 ? .106 : .09;
  return count <= 15 ? .074 : count <= 20 ? .059 : .049;
}

export function renderLetter(template, {body, imprint, hasPhotos, fanPhotos}, settings, assets, effect) {
  const {wax, grain, makerMark, opening, fontCSS, preview, photoFan, photoViewer} = assets;
  const {paper, ribbon, writingFont, fontSize, wideMargins, paperTexture, textureStrength,
    paperEmbossing, embossingDepth, marginStyle, inkStrength} = settings;
  const opacity = paperEmbossing === 'none' ? 0 : embossOpacity(embossingDepth);
  // The signature and both halves of the wax share one PNG, even without scripts.
  const {text, shape, color, emblemPNG} = imprint;
  const payload = JSON.stringify(stationery(settings, imprint))
    .replaceAll('<', '\\u003c').replaceAll('>', '\\u003e').replaceAll('&', '\\u0026');
  // File previews can block scripts. Use enum identifiers and validated base64 in attributes.
  const id = value => typeof value === 'string' && /^[A-Za-z]+$/.test(value) ? value : '';
  const number = (value, fallback) => Number.isFinite(value) ? value : fallback;
  const slots = {
    BODY: body, PAYLOAD: payload, WAX: wax, GRAIN: grain, OPENING: opening, PREVIEW: preview,
    EFFECT: Object.keys(letterEffects).includes(effect) ? effect : 'none',
    PHOTO_FAN: fanPhotos ? photoFan : '',
    PHOTO_VIEWER: hasPhotos ? photoViewer : '',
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
    SEAL_SIZE: sealLetterSize(text)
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

export async function asset(name) {
  const response = await fetch(new URL('./assets/' + name, import.meta.url));
  if (!response.ok) throw new Error('Could not load ' + name + ' from Inkrail’s installation.');
  return response;
}

export function base64Blob(blob) {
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

export async function buildLetter(letter, settings, effect) {
  const {shape, color} = letter.imprint;
  const [template, wax, grain, makerMark, opening, fontCSS, preview, photoFan, photoViewer] = await Promise.all([
    asset('InteractiveLetter.html').then(response => response.text()),
    base64Asset(`letter-seal-${shape}-${color}.png`), base64Asset('paper-grain.webp'),
    settings.paperEmbossing === 'makerMark' && embossOpacity(settings.embossingDepth) ? base64Asset('maker-mark.png') : null,
    base64Asset('letter-opening.mp3'),
    embeddedFontCSS(settings.writingFont, letter.body, letter.mac, !letter.imprint.emblemPNG),
    effect !== 'none' && Object.keys(letterEffects).includes(effect)
      ? asset(`LetterEffect-${effect}.html`).then(response => response.text()) : '',
    letter.fanPhotos ? asset('LetterEffect-photoFan.html').then(response => response.text()) : '',
    letter.hasPhotos ? asset('LetterEffect-photoViewer.html').then(response => response.text()) : ''
  ]);
  return renderLetter(template, letter, settings, {wax, grain, makerMark, opening, fontCSS, preview, photoFan, photoViewer}, effect);
}
