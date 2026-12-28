import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import test from 'node:test';
import {defaults} from '../ui/defaults.js';
import {embossPath} from '../ui/desk.js';
import {interactiveLetterHTML, makeInteractiveLetter} from '../ui/interactive-letter.js';
import {sealColors, sealShapes} from '../ui/seal.js';

const read = path => readFileSync(new URL('../../../' + path, import.meta.url), 'utf8');
const {letters, settings, invalidTemplates} = JSON.parse(read('scripts/fixtures/interactive-letter.json'));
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

test('Embed the chosen wax, maker’s mark, full grain and regular WOFF2 once for a default letter', async t => {
  serveAssets(t);
  const grain = resource('paper-grain.webp').toString('base64');
  const maker = resource('maker-mark.png').toString('base64');
  const regular = resource('CourierPrime-Regular.woff2').toString('base64');
  for (const shape of Object.keys(sealShapes)) {
    for (const color of Object.keys(sealColors)) {
      const html = await makeInteractiveLetter({text:'Hello'}, defaults, {shape, color, text:'A'});
      assert.ok(Buffer.byteLength(html) < 650_000, 'A short default letter should stay under 650 KB.');
      const wax = resource(`letter-seal-${shape}-${color}.png`).toString('base64');
      assert.ok(html.includes(`data:image/png;base64,${wax}"`));
      assert.ok(html.includes(`--maker-mark:url("data:image/png;base64,${maker}")`));
      assert.ok(html.includes(`data:image/webp;base64,${grain}"`));
      assert.ok(html.includes(`data:font/woff2;base64,${regular}") format("woff2")`));
      assert.equal(html.match(/data:(?:font|image)\/[\w+-]+;base64,/g).length, 4);
    }
  }
});
