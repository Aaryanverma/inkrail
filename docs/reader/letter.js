import {buildLetter, escapeText, letterBody, letterEffects, stationery} from './letter-template.js';
import {maximumCaptionLength, maximumCount, sealTextLimit, validEmblem, validJPEG} from './letter-images.js';
import {typefaces} from './writing-fonts.js';
import {maxBytes} from './share.js';
import {fileLimit} from './packet.js';

function check(condition) {
  if (!condition) throw new Error('This isn’t a supported Inkrail letter. Check the file or ask for a fresh link.');
}

// The exporters escape exactly these three characters. Decode only once.
// Text goes back through the exporter's escaping before entering the template.
function decodeText(value) {
  return value.replaceAll('&gt;', '>').replaceAll('&lt;', '<').replaceAll('&amp;', '&');
}

// Use the desks' grapheme limits so joined emoji count as a single character.
// Bound a run of combining marks too, even on older browsers without Segmenter.
const graphemes = Intl.Segmenter && new Intl.Segmenter();
function checkLabel(value, limit) {
  check(typeof value === 'string' && value.length <= 4096);
  if (value.length <= limit || !graphemes) return;
  let count = 0;
  for (const _ of graphemes.segment(value)) check(++count <= limit);
}

// Read a closed vocabulary of paragraphs and inline marks, never arbitrary
// HTML. The sticky match must consume every character in order, including
// every '<'. No DOM is created and no imported resource can start a request.
function readWriting(source) {
  const token = /<(p|h[1-6]|blockquote)( class="(?:literal|list)-line")? dir="auto">|<(strong|em|u|del|code|br)>|<\/(strong|em|u|del|code|p|h[1-6]|blockquote)>|[^<]+/y;
  const stack = [];
  let output = '';
  while (token.lastIndex < source.length) {
    const match = token.exec(source);
    check(match);
    const [raw, block, style, mark, end] = match;
    if (block) {
      check(!stack.length && (!style || block === 'p'));
      stack.push(block);
    } else if (mark) {
      check(stack.length && !stack.includes(mark));
      if (mark !== 'br') stack.push(mark);
    } else if (end) {
      check(stack.pop() === end);
    } else {
      check(stack.length || !raw.trim());
      check(!/>|&(?!amp;|lt;|gt;)/.test(raw));
      output += escapeText(decodeText(raw));
      continue;
    }
    output += raw;
  }
  check(!stack.length);
  return output;
}

function readBody(body) {
  check(typeof body === 'string' && body.length <= maxBytes);
  let count = 0;
  const sheets = body.split(/<\/section><section class="sheet" aria-label="Page \d+">/).map(page => {
    const source = page.trim();
    const header = /^<span class="margin left" aria-hidden="true"><\/span><span class="margin right" aria-hidden="true"><\/span><span class="emboss" aria-hidden="true">(?:<span><\/span>)?<\/span>\s*<div class="writing">/.exec(source);
    check(header);
    const end = source.indexOf('</div>', header[0].length);
    check(end !== -1);
    const writing = readWriting(source.slice(header[0].length, end));
    const gallery = source.slice(end + '</div>'.length);
    const polaroids = [];
    if (gallery) {
      const start = '<div class="polaroids">';
      check(gallery.startsWith(start) && gallery.endsWith('</div>'));
      const prints = gallery.slice(start.length, -'</div>'.length);
      const photo = /<figure><img alt="Polaroid" src="data:image\/jpeg;base64,([A-Za-z0-9+/=]+)">(?:<figcaption dir="auto">([^<]*)<\/figcaption>)?<\/figure>/y;
      while (photo.lastIndex < prints.length) {
        const match = photo.exec(prints);
        check(match && ++count <= maximumCount && validJPEG(match[1]));
        const encoded = match[2] ?? '';
        check(encoded.length <= 4096 * 5); // &amp; is the longest escape.
        const caption = decodeText(encoded);
        checkLabel(caption, maximumCaptionLength);
        polaroids.push({jpeg:match[1], caption});
      }
    }
    return {writing, polaroids};
  });
  return {body:letterBody(sheets, sheet => sheet.writing), count};
}

function inRange(number, min, max) {
  return Number.isFinite(number) && number >= min && number <= max;
}

function validate(data) {
  const {settings:s, effect, fanPhotos, emblemPNG, mac} = data ?? {};
  checkLabel(s?.seal?.text, sealTextLimit);
  check(s.seal.text.trim());
  check(['round', 'oval', 'scalloped'].includes(s.seal.shape));
  check(['oxblood', 'forest', 'navy', 'plum'].includes(s.seal.color));
  check(['ivory', 'cream', 'white'].includes(s.paper));
  check(['carbon', 'midnight', 'oxblood'].includes(s.ribbon));
  check(['classic', 'smooth', 'laid', 'cotton'].includes(s.paperTexture));
  check(['none', 'botanical', 'monogram', 'sunburst', 'makerMark'].includes(s.paperEmbossing));
  check(['none', 'botanical', 'ledger', 'artDeco', 'celestial'].includes(s.marginStyle));
  check(typeof s.writingFont === 'string' && Object.hasOwn(typefaces, s.writingFont));
  check(inRange(s.fontSize, 15, 28) && inRange(s.inkStrength, .35, 1));
  check(inRange(s.textureStrength, 0, 1) && inRange(s.embossingDepth, 0, 1));
  check(typeof s.wideMargins === 'boolean' && typeof fanPhotos === 'boolean');
  check(typeof effect === 'string' && Object.hasOwn(letterEffects, effect));
  check(emblemPNG == null || validEmblem(emblemPNG));
  const {body, count} = readBody(data.body);
  return {
    settings:stationery(s, s.seal), body, effect, fanPhotos:fanPhotos && count > 1,
    ...(emblemPNG && {emblemPNG}), ...(mac === true && {mac:true})
  };
}

export function parseLetter(html) {
  check(typeof html === 'string' && html.length <= fileLimit);
  const metadata = /<script type="application\/json" id="stationery">([^<]*)<\/script>/.exec(html);
  const headEnd = html.indexOf('</head>');
  const start = '<div id="letter-body">';
  const from = html.indexOf(start);
  const to = html.indexOf('<div id="signature-seal"', from);
  check(metadata && metadata[1].length < 65536 && headEnd !== -1 && from > headEnd && to > from);
  let settings;
  try { settings = JSON.parse(metadata[1]); } catch { check(false); }

  // v0.1.3 had one unwrapped sheet. v0.2.0 embedded the emblem in the
  // signature image. Current exports share a single CSS image on both seals.
  const section = '<section class="sheet" aria-label="Page 1">';
  const inner = html.slice(from + start.length, to).trim();
  let body;
  if (inner.startsWith(section)) {
    body = inner.slice(section.length);
  } else {
    check(inner.endsWith('</div>'));
    body = letterBody([inner.slice(0, -'</div>'.length)], value => value);
  }
  const head = html.slice(0, headEnd);
  const root = /^\s*<!doctype html>\s*<html\b([^>]*)>/i.exec(head);
  check(root);
  const effect = /\bdata-effect="([^"]+)"/.exec(root[1])?.[1] ?? 'none';
  const emblemPNG = /--emblem:url\("data:image\/png;base64,([^"]+)"/.exec(head)?.[1]
    ?? /<img class="emblem" alt="" src="data:image\/png;base64,([^"]+)"/.exec(html)?.[1];
  return validate({
    settings, body, effect, emblemPNG, fanPhotos:html.includes('<script id="photo-fan">'),
    mac:head.includes(':root{--font:"') && !head.includes('.writing{font-')
  });
}

// Fragments and decrypted documents are just as untrusted as picked files.
// Only the reader's own template, scripts, styles, fonts and audio are used.
export async function renderLetter(data) {
  const {settings, body, effect, fanPhotos, emblemPNG, mac} = validate(data);
  return buildLetter({
    body, imprint:{...settings.seal, emblemPNG}, hasPhotos:body.includes('<figure>'), fanPhotos, mac
  }, settings, effect);
}
