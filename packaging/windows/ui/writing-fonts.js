import {handwritingFonts} from './handwriting.js';

// The keys are persisted settings shared with macOS. The web hosts use bundled
// families, so a missing system font cannot silently merge two picker entries.
function fourStyles(base) {
  return [
    {file:base+'-Regular.woff2'}, {file:base+'-Bold.woff2', weight:700},
    {file:base+'-Italic.woff2', italic:true}, {file:base+'-BoldItalic.woff2', weight:700, italic:true}
  ];
}

function variablePair(base, weight, stretch) {
  return [{file:base+'.woff2', weight, stretch}, {file:base+'-Italic.woff2', weight, stretch, italic:true}];
}

const typewriter = {family:'Roboto Serif', generic:'serif', faces:variablePair('RobotoSerif', '100 900', '50% 150%')};
export const typefaces = Object.freeze({
  courier: {family:'Courier Prime', generic:'monospace', faces:fourStyles('CourierPrime')},
  americanTypewriter: typewriter,
  menlo: {family:'IBM Plex Mono', generic:'monospace', faces:fourStyles('IBMPlexMono')},
  georgia: {family:'Gelasio', generic:'serif', faces:variablePair('Gelasio', '400 700')},
  courierNew: {family:'Cousine', generic:'monospace', faces:fourStyles('Cousine')},
  typewriterLight: {...typewriter, label:'Roboto Serif Light', weight:300},
  typewriterCondensed: {...typewriter, label:'Roboto Serif Condensed', stretch:'condensed'},
  monaco: {family:'Inconsolata', generic:'monospace', faces:[{file:'Inconsolata.woff2', weight:'200 900'}]},
  ...Object.fromEntries(Object.entries(handwritingFonts).map(([id, {family,file}]) =>
    [id, {family, generic:'cursive', faces:[{file, weight:id==='caveat'?'400 700':400}]}]))
});

export function typeface(id) {
  return Object.hasOwn(typefaces,id) ? typefaces[id] : typefaces.courier;
}

export const fontStack = font => `"Inkrail ${font.family}", ${font.generic}`;

// One definition for both the local stylesheet and the self-contained reader.
export function fontFaceCSS(font, face, url) {
  const style = face.italic ? 'italic' : 'normal';
  return `@font-face{font-family:"Inkrail ${font.family}";font-style:${style};font-weight:${face.weight ?? 400};` +
    `font-stretch:${face.stretch ?? 'normal'};font-display:swap;src:url("${url}") format("woff2")}`;
}

export function installWritingFonts() {
  const families = new Map(Object.values(typefaces).map(font=>[font.family,font]));
  const style = document.createElement('style');
  style.textContent = Array.from(families.values()).flatMap(font => font.faces.map(face =>
    fontFaceCSS(font, face, new URL('./assets/'+face.file, import.meta.url).href))).join('\n');
  document.head.append(style);
}
