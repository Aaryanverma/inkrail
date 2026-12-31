import {sealTextLimit} from './letter-images.js';

// Register the face before waiting for document.fonts.ready in print.
const family = '"Inkrail Cinzel Decorative",Georgia,serif';
const graphemes = Intl.Segmenter && new Intl.Segmenter();
let fontReady;
function loadSealFont() {
  if (!fontReady) {
    const url = new URL('./assets/CinzelDecorative-Bold.woff2', import.meta.url);
    const face = new FontFace('Inkrail Cinzel Decorative', 'url("' + url + '")', {weight:'700'});
    document.fonts.add(face);
    fontReady = face.load().catch(() => null); // Fall back to the system serif if unavailable.
  }
  return fontReady;
}

// Measure at a fixed size to keep fractional widths and the swashes of
// decorative capitals. Positions are centered alphabetic baselines in a
// 120 × 96 tile.
export function sealLayout(ctx, text, oval) {
  if (!text.trim()) return {size:0, lines:[]};
  ctx.font = 'bold 100px ' + family;
  ctx.textAlign = 'center';
  const measured = new Map();
  function measure(word) {
    if (!measured.has(word)) {
      const m = ctx.measureText(word);
      measured.set(word, {
        text:word, width:Math.max(m.width, m.actualBoundingBoxLeft + m.actualBoundingBoxRight) / 100,
        center:(m.actualBoundingBoxLeft - m.actualBoundingBoxRight) / 200,
        ascent:m.actualBoundingBoxAscent / 100, descent:m.actualBoundingBoxDescent / 100
      });
    }
    return measured.get(word);
  }

  const breaks = graphemes ? Array.from(graphemes.segment(text), g => g.index) : [0];
  const n = breaks.length, width = oval ? 66.6 : 52.4, height = oval ? 29 : 34;
  const cap = n <= 2 ? 28 : n === 3 ? 25 : n < 7 ? 24 : 22;
  const splitPenalty = n > 12 && !text.includes(' ') ? .09 : .285;
  let best;
  function consider(...cuts) {
    const rows = cuts.length + 1;
    const lines = [...cuts, text.length].map((end, i) => text.slice(i ? cuts[i-1] : 0, end).trim());
    if (lines.some(line => !line)) return;
    const metrics = lines.map(measure);
    const widths = metrics.map(m => m.width);
    // The top and bottom of a three-line inscription are nearer the rim.
    const widest = rows === 3 ? Math.max(widths[0] / .824, widths[1], widths[2] / .824)
      : Math.max(...widths) / (rows === 2 ? .92 : 1);
    const leading = 1.035;
    const top = Math.max(...metrics.map((m,i) => m.ascent - leading * i));
    const bottom = Math.max(...metrics.map((m,i) => m.descent + leading * i));
    const size = Math.min(cap, width / widest, height / Math.max(1 + (rows - 1) * leading, top + bottom));
    // Prefer whole words, then balance lines. Allow a long unbroken name
    // to wrap instead of shrinking it to a hairline.
    const splits = cuts.filter(i => text[i-1] !== ' ' && text[i] !== ' ').length;
    const imbalance = 1 - Math.min(...widths) / (Math.max(...widths) || 1);
    const score = size * (1 - (oval ? .128 : .069) * (rows - 1) - splitPenalty * splits - .052 * imbalance);
    if (best && best.score >= score) return;
    const baseline = 45.1 + size * (top - bottom) / 2;
    best = {size, score, lines:metrics.map((m,i) => ({
      text:m.text, x:60 + size * m.center, y:baseline + size * leading * i
    }))};
  }
  consider();
  // Only search within the supported 24 graphemes. Older browsers without
  // Segmenter keep the entire inscription together, including joined emoji.
  if (n <= sealTextLimit) for (let i = 1; i < n; i++) {
    consider(breaks[i]);
    for (let j = i + 1; j < n; j++) consider(breaks[i], breaks[j]);
  }
  return {size:best.size, lines:best.lines};
}

export async function drawInscription(canvas, {text, shape, color}) {
  // Preserve the literal text for accessibility and let the browser decide
  // the base direction, including on a detached canvas for a QR card.
  canvas.dir = 'auto';
  canvas.textContent = text;
  await loadSealFont();
  const oval = shape === 'oval';
  const scale = 6;
  canvas.width = 120 * scale;
  canvas.height = 96 * scale;
  const ctx = canvas.getContext('2d', {willReadFrequently:true});
  if (CSS.supports('selector(:dir(rtl))')) ctx.direction = canvas.matches(':dir(rtl)') ? 'rtl' : 'ltr';
  else {
    const label = document.createElement('span');
    label.hidden = true;
    label.dir = 'auto';
    label.textContent = text;
    document.body.append(label);
    ctx.direction = getComputedStyle(label).direction;
    label.remove();
  }
  const {size, lines} = sealLayout(ctx, text, oval);
  if (!lines.length) return canvas;
  ctx.scale(scale, scale);
  ctx.font = 'bold ' + size + 'px ' + family;
  for (const line of lines) ctx.fillText(line.text, line.x, line.y);

  function diamond(x, y, w, h) {
    ctx.beginPath();
    ctx.moveTo(x, y-h); ctx.lineTo(x+w, y); ctx.lineTo(x, y+h); ctx.lineTo(x-w, y);
    ctx.fill();
  }
  for (const sign of [-1, 1]) {
    const y = 45.1 + sign * (oval ? 18.85 : 22);
    diamond(60, y, 1.8, 2.35);
    for (const side of [-1, 1]) {
      diamond(60 + side * 7.32, y, 4.13, .385);
      ctx.beginPath();
      ctx.arc(60 + side * 13, y, .53, 0, Math.PI * 2);
      ctx.fill();
    }
  }

  // Soften the cut with a 3×3 kernel. Sample along the light direction to
  // leave the upper edge in shade and a fine glint on the lower wax lip.
  ctx.resetTransform();
  const left = 20 * scale, top = 16 * scale, width = 80 * scale, height = 58 * scale;
  const image = ctx.getImageData(left, top, width, height);
  const pixels = image.data, plane = new Float32Array(width * height);
  const alpha = i => pixels[i * 4 + 3] / 255;
  for (let i = width + 1; i < plane.length - width - 1; i++) {
    plane[i] = .25 * alpha(i) + .125 * (alpha(i-1) + alpha(i+1) + alpha(i-width) + alpha(i+width)) +
      .0625 * (alpha(i-1-width) + alpha(i+1-width) + alpha(i-1+width) + alpha(i+1+width));
  }
  const gold = {oxblood:[216,180,111], forest:[214,183,121], navy:[216,184,125], plum:[218,182,121]}[color];
  const rim = {oxblood:[249,131,98], forest:[119,209,159], navy:[119,172,234], plum:[214,130,181]}[color];
  const depth = Math.min(1, size / 19);
  const step = Math.max(1, Math.round((.2 + .8 * depth) * scale * .425));
  const offset = Math.round(.67 * step) + width * step;
  for (let i = offset; i < plane.length - offset; i++) {
    const a = plane[i], above = plane[i-offset], below = plane[i+offset];
    if (!a && !above && !below) continue;
    const k = i * 4, fill = alpha(i);
    const x = (i % width + left) / scale - 60, y = (Math.floor(i / width) + top) / scale - 45.1;
    const tint = 6.5 * Math.sin(.22*x - .29*y) + 4.2 * Math.sin(.42*y + .12*x) +
      3.6 * Math.cos(.51*x + .14*y) - .21*y - .12*x;
    const wall = Math.min(1, .70 * Math.max(0, below - a) + .56 * a * (1 - fill));
    const lip = .57 * Math.max(0, above - a);
    // Composite the translucent rim and the gold over any of the wax tiles.
    const opacity = 1 - (1 - wall) * (1 - lip) * (1 - fill);
    if (!opacity) continue;
    for (let b = 0; b < 3; b++) {
      const metal = (gold[b] + tint) * (1 - (.20 + .38 * depth) * (1 - above)) + (15 + depth * 12) * (1 - below);
      pixels[k+b] = (rim[b] * lip * (1 - fill) + metal * fill) / opacity;
    }
    pixels[k+3] = 255 * opacity;
  }
  ctx.putImageData(image, left, top);
  return canvas;
}
