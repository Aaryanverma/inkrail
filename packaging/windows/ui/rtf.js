import {defaults} from './defaults.js';
import {handwritingFonts} from './handwriting.js';
import {emphasis, formattedParagraphs, letterSheets} from './markdown.js';

// RTF names installed typefaces, independent of the editor's CSS aliases.
const fonts = {
  courier: '\\fmodern Courier Prime',
  courierNew: '\\fmodern Courier New',
  menlo: '\\fmodern Menlo',
  monaco: '\\fmodern Monaco',
  georgia: '\\froman Georgia',
  americanTypewriter: '\\froman American Typewriter',
  typewriterLight: '\\froman American Typewriter Light',
  typewriterCondensed: '\\froman American Typewriter Condensed',
  ...Object.fromEntries(Object.entries(handwritingFonts).map(([id, {family}]) => [id, '\\fscript ' + family]))
};
const controls = [
  [emphasis.bold, '\\b'], [emphasis.italic, '\\i'], [emphasis.underline, '\\ul'],
  [emphasis.strikethrough, '\\strike'],
  // Word uses highlight, while TextEdit reads the character background.
  [emphasis.code, '\\highlight1\\cb1']
];

function escapeText(text) {
  // \u takes a signed UTF-16 unit and one fallback character, including
  // a separate escape for each half of a surrogate pair.
  return text.replace(/[{}\\]|[^\x20-\x7e]/g, ch => {
    if (ch === '\t') return '\\tab ';
    if (ch === '{' || ch === '}' || ch === '\\') return '\\' + ch;
    const n = ch.charCodeAt(0);
    return '\\u' + (n > 32767 ? n - 65536 : n) + '?';
  });
}

function renderSpan({text, mask}) {
  const content = escapeText(text);
  if (!mask) return content;
  let style = '';
  for (const [flag, control] of controls) if (mask & flag) style += control;
  return '{' + style + ' ' + content + '}';
}

export function exportRTF(page, settings = defaults) {
  const font = Object.hasOwn(fonts, settings.writingFont) ? fonts[settings.writingFont] : fonts.courier;
  const size = Number.isFinite(settings.fontSize) ? settings.fontSize : defaults.fontSize;
  const twips = em => Math.round(size * em * 20);
  const renderParagraph = ({prefix, spans}) => {
    let style = '', scale = 1;
    if (prefix?.kind === 'heading') {
      scale = 1.05 + (6 - prefix.level) * .08;
      style = '\\b\\sb' + twips(.30) + '\\sa' + twips(.20);
    } else if (prefix?.kind === 'quote') {
      style = '\\li' + twips(1);
    } else if (prefix?.kind === 'list') {
      const marker = twips(prefix.source.length * .6);
      style = '\\li' + (twips(.5) + marker) + '\\fi-' + marker;
    }
    return '\\pard\\plain\\f0\\fs' + Math.round(size * scale * 2) + style + ' ' + spans.map(renderSpan).join('');
  };
  const sheets = letterSheets(page).map(sheet =>
    Array.from(formattedParagraphs(sheet), renderParagraph).join('\\par\n'));
  return '{\\rtf1\\ansi\\uc1\\deff0{\\fonttbl{\\f0' + font + ';}}' +
    '{\\colortbl;\\red232\\green232\\blue232;}\n' + sheets.join('\\page\n') + '}';
}
