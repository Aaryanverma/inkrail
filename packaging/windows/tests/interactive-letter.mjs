import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {defaults} from '../ui/defaults.js';
import {embossPath} from '../ui/desk.js';
import {interactiveLetterHTML, makeInteractiveLetter} from '../ui/interactive-letter.js';
import {sealColors, sealShapes} from '../ui/seal.js';
import {fontFaceCSS, typefaces} from '../ui/writing-fonts.js';

const read = path => readFileSync(new URL('../../../' + path, import.meta.url), 'utf8');
const {letters, settings, invalidTemplates, polaroid} = JSON.parse(read('scripts/fixtures/interactive-letter.json'));
const template = read('Sources/Inkrail/Resources/InteractiveLetter.html');
const assets = {wax:'wax', grain:'grain', makerMark:'maker', opening:'opening', fontCSS:'', preview:''};

function render(source, letter) {
  return interactiveLetterHTML(source, letter, {...defaults, ...settings}, letter.seal, assets, 'none');
}

for (const letter of letters) {
  test(letter.name, () => {
    const html = render(template, letter);
    const writing = Array.from(html.matchAll(/<div class="writing">(.*?)<\/div>/gs), match => match[1]);
    assert.deepEqual(writing, letter.expectedWriting.map(lines => lines.join('')));
    assert.equal(html.split(letter.expectedMark).length - 1, 3, 'Two seal halves and one signature');
  });
}

for (const {name, token, replacement} of invalidTemplates) {
  test(name, () => {
    const invalid = template.replaceAll(token, replacement);
    assert.throws(() => render(invalid, letters[0]), /letter template/i);
  });
}

test('Reject invalid seal names before requesting artwork', async t => {
  const fetch = t.mock.method(globalThis, 'fetch', () => new Response(null, {status:404}));
  const invalid = {...letters[0].seal, shape:'missing'};
  await assert.rejects(makeInteractiveLetter(letters[0], defaults, invalid), /choose a seal/);
  assert.equal(fetch.mock.callCount(), 0);
});

const resource = name => readFileSync(new URL('../../../Sources/Inkrail/Resources/' + name, import.meta.url));

test('The editor loads each writing style from the WOFF2 face embedded in offline letters', () => {
  for (const font of Object.values(typefaces)) {
    for (const face of font.faces) {
      assert.ok(face.file.endsWith('.woff2'), face.file);
      assert.equal(resource(face.file).toString('ascii', 0, 4), 'wOF2', face.file);
      const url = './assets/' + face.file;
      assert.ok(fontFaceCSS(font, face, url).includes(`url("${url}") format("woff2")`));
    }
  }
});

function serveAssets(t) {
  // Use the real bundled files in place of the web host and its FileReader.
  const directory = new URL('../ui/assets/', import.meta.url).href;
  const fetch = t.mock.method(globalThis, 'fetch', async url => {
    assert.ok(url.href.startsWith(directory));
    return new Response(resource(url.href.slice(directory.length)));
  });
  globalThis.FileReader = class {
    async readAsDataURL(blob) {
      this.result = 'data:;base64,' + Buffer.from(await blob.arrayBuffer()).toString('base64');
      this.onload();
    }
  };
  t.after(() => { delete globalThis.FileReader; });
  return fetch;
}

test('Place embedded photos on the correct sheets, with safe captions and one offline handwriting font', async t => {
  serveAssets(t);
  const {seal} = letters[0];
  const letter = {text:'First\f\fLast', seal,
    polaroids:[polaroid, {...polaroid, sheet:2, caption:''}, {...polaroid, jpeg:'" onerror="alert(1)'}]};
  const html = await makeInteractiveLetter(letter, defaults, seal);
  const sheets = html.split('<section class="sheet"').slice(1).map(part => part.split('</section>')[0]);
  assert.deepEqual(sheets.map(sheet => sheet.split('data:image/jpeg;base64,' + polaroid.jpeg).length - 1), [1,0,1]);
  assert.ok(!html.includes('onerror="alert(1)'));
  assert.ok(sheets[0].includes('<figcaption dir="auto">May &lt;/script&gt; &amp; __INKRAIL_WAX__</figcaption>'));
  assert.ok(sheets[0].indexOf('First') < sheets[0].indexOf('<figure>'));
  assert.ok(sheets[2].indexOf('<figure>') < sheets[2].indexOf('id="signature-seal"'));
  assert.ok(!sheets[2].includes('<figcaption'));
  const caveat = resource('Caveat.woff2').toString('base64');
  assert.equal(html.split(caveat).length, 2);

  const photoOnly = {text:'', polaroids:[polaroid]};
  const captioned = await makeInteractiveLetter(photoOnly, {...defaults, writingFont:'caveat'}, seal);
  assert.ok(captioned.includes('data:image/jpeg;base64,' + polaroid.jpeg));
  assert.equal(captioned.split(caveat).length, 2);
  const locked = await makeInteractiveLetter(photoOnly, defaults, seal, 'May');
  assert.ok(!locked.includes(polaroid.jpeg) && !locked.includes('__INKRAIL_WAX__'));
});

test('Include one offline viewer only for exported prints, without duplicating the photos', async t => {
  const fetch = serveAssets(t);
  const {seal} = letters[0];
  const viewer = resource('LetterEffect-photoViewer.html').toString();
  const requests = () => fetch.mock.calls.filter(({arguments:[url]}) => url.pathname.endsWith('/LetterEffect-photoViewer.html'));
  for (const polaroids of [[], [{...polaroid, sheet:1}, {...polaroid, jpeg:'invalid'}]]) {
    const html = await makeInteractiveLetter({text:'Hello', polaroids}, defaults, seal);
    assert.ok(!html.includes(viewer) && !html.includes('data:image/jpeg'));
  }
  assert.equal(requests().length, 0);
  for (const count of [1, 2]) {
    const page = {text:'', polaroids:Array(count).fill(polaroid)};
    const before = requests().length;
    const html = await makeInteractiveLetter(page, defaults, seal);
    assert.equal(requests().length - before, 1);
    assert.equal(html.split(viewer).length, 2);
    assert.ok(html.includes('<dialog id="photo-viewer"'));
    assert.equal(html.includes('id="photo-fan"'), count > 1);
    assert.equal(html.split('data:image/jpeg;base64,' + polaroid.jpeg).length - 1, count);
  }
});

test('Fan out two or more valid prints by default, with a per-export opt-out', async t => {
  const fetch = serveAssets(t);
  const {seal} = letters[0];
  const letter = {text:'First\fLast', polaroids:[polaroid, {...polaroid, sheet:1}]};
  const fan = resource('LetterEffect-photoFan.html').toString();
  const viewer = resource('LetterEffect-photoViewer.html').toString();
  const requests = () => fetch.mock.calls.filter(({arguments:[url]}) => url.pathname.endsWith('/LetterEffect-photoFan.html'));
  const plain = await makeInteractiveLetter(letter, defaults, seal, null, 'none', false);
  const single = {...letter, polaroids:[polaroid, {...polaroid, sheet:2}, {...polaroid, jpeg:'invalid'}]};
  const skipped = await makeInteractiveLetter(single, defaults, seal, null, 'none', true);
  assert.equal(requests().length, 0);
  assert.ok(!plain.includes(fan) && !skipped.includes(fan));
  assert.ok(plain.includes(viewer) && skipped.includes(viewer));

  const html = await makeInteractiveLetter(letter, defaults, seal, null, 'snow');
  assert.equal(requests().length, 1);
  assert.equal(html.split(fan).length, 2);
  assert.equal(html.split(viewer).length, 2);
  assert.ok(html.includes('data-effect="snow"'));
  assert.equal(html.split('data:image/jpeg;base64,' + polaroid.jpeg).length, 3);
  const photoAssets = {...assets, photoFan:fan, photoViewer:viewer};
  const sync = interactiveLetterHTML(template, letter, defaults, seal, photoAssets, 'none');
  assert.ok(sync.includes(fan) && sync.includes(viewer) && sync.includes('data-effect="none"'));
  assert.ok(!interactiveLetterHTML(template, letter, defaults, seal, photoAssets, 'none', false).includes(fan));
  const locked = await makeInteractiveLetter(letter, defaults, seal, 'May');
  assert.ok(!locked.includes(fan) && !locked.includes(viewer) && !locked.includes(polaroid.jpeg));
});

test('Reuse the desk contours and relief on every sheet without loading unused artwork', async t => {
  const fetch = serveAssets(t);
  const letter = letters[1];
  for (const [paperEmbossing, embossingDepth] of [
    ['monogram', .25], ['botanical', .5], ['sunburst', 1.1], ['none', 1], ['makerMark', 0], ['sunburst', 0]
  ]) {
    const html = await makeInteractiveLetter(letter, {...defaults, paperEmbossing, embossingDepth}, letter.seal);
    const opacity = paperEmbossing === 'none' ? 0 : Math.pow(Math.min(1, embossingDepth), .72);
    const path = opacity ? embossPath(paperEmbossing) : '';
    if (opacity) assert.ok(path, 'Missing desk contour for ' + paperEmbossing);
    assert.ok(html.includes(`data-emboss="${opacity ? paperEmbossing : 'none'}"`));
    assert.ok(html.includes(`"paperEmbossing":"${paperEmbossing}"`));
    assert.ok(html.includes(`d='${path}'`), 'Wrong contour for ' + paperEmbossing);
    assert.ok(html.includes(`--mark-alpha:${opacity};`));
    assert.ok(html.includes('--maker-mark:none'));
    assert.equal(html.match(/class="emboss"/g).length, letter.expectedWriting.length);
  }
  assert.ok(!fetch.mock.calls.some(({arguments:[url]}) => url.pathname.endsWith('/maker-mark.png')));
});

test('Embed each wax, grain, maker’s mark, writing and seal font just once', async t => {
  serveAssets(t);
  const grain = resource('paper-grain.webp').toString('base64');
  const maker = resource('maker-mark.png').toString('base64');
  const regular = resource('CourierPrime-Regular.woff2').toString('base64');
  const inscription = resource('CinzelDecorative-Bold.woff2').toString('base64');
  for (const shape of Object.keys(sealShapes)) {
    for (const color of Object.keys(sealColors)) {
      const html = await makeInteractiveLetter({text:'Hello'}, defaults, {shape, color, text:'A'});
      assert.ok(Buffer.byteLength(html) < 650_000, 'A short default letter should stay under 650 KB.');
      const wax = resource(`letter-seal-${shape}-${color}.png`).toString('base64');
      assert.ok(html.includes(`data:image/png;base64,${wax}"`));
      assert.ok(html.includes(`--maker-mark:url("data:image/png;base64,${maker}")`));
      assert.ok(html.includes(`data:image/webp;base64,${grain}"`));
      assert.ok(html.includes(`data:font/woff2;base64,${regular}") format("woff2")`));
      assert.ok(html.includes(`data:font/woff2;base64,${inscription}") format("woff2")`));
      assert.ok(html.includes('Inkrail Cinzel Decorative') && html.includes('Natanael Gama'));
      assert.equal(html.match(/data:(?:font|image)\/[\w+-]+;base64,/g).length, 5);
    }
  }
});
