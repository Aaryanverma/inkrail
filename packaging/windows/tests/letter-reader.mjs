import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {once} from 'node:events';
import {readFileSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
import {runInNewContext} from 'node:vm';
import test from 'node:test';
import {defaults} from '../ui/defaults.js';
import {interactiveLetterData, makeInteractiveLetter} from '../ui/interactive-letter.js';
import {encodeLetter, readerURL} from '../ui/share.js';
import {parseLetter, renderLetter} from '../../../docs/reader/letter.js';

const repo = new URL('../../../', import.meta.url);
const read = path => readFileSync(new URL(path, repo), 'utf8');
const {letters, settings, polaroid} = JSON.parse(read('scripts/fixtures/interactive-letter.json'));
const paper = {...defaults, ...settings};
const emblemPNG = 'iVBORw0KGgoAAAANSUhEUgAAAAkAAAAJCAYAAADgkQYQAAAAKklEQVR4nGNgQAMfb+1+iC6GAQgqAimAYYIKMBRikyRJMXluItp3uBQBADW+Yqwo5MF2AAAAAElFTkSuQmCC';

function localAssets(t, {sample = false} = {}) {
  const desktop = new URL('../ui/assets/', import.meta.url);
  const site = new URL('docs/reader/assets/', repo);
  t.mock.method(globalThis, 'fetch', async url => {
    if (typeof url === 'string') url = new URL(url, new URL('../', site));
    if (url.href.startsWith(desktop.href)) {
      url = new URL('Sources/Inkrail/Resources/' + url.href.slice(desktop.href.length), repo);
    } else if (!sample || url.href !== new URL('docs/sunday-rain.html', repo).href) {
      assert.ok(url.href.startsWith(site.href), 'The reader may only fetch its own assets');
    }
    return new Response(readFileSync(url));
  });
  globalThis.FileReader = class {
    async readAsDataURL(blob) {
      this.result = 'data:;base64,' + Buffer.from(await blob.arrayBuffer()).toString('base64');
      this.onload();
    }
  };
  t.after(() => { delete globalThis.FileReader; });
}

test('Pages ships the current desktop templates, renderer, images, sounds and fonts', () => {
  const script = fileURLToPath(new URL('scripts/sync-letter-reader.mjs', repo));
  execFileSync(process.execPath, [script, '--check']);
});

async function mountReader(t, fragment) {
  const location = new URL(readerURL + '#' + fragment);
  const listeners = {};
  const frame = Promise.withResolvers();
  const fields = new Map();
  function get(id) {
    if (!fields.has(id)) fields.set(id, {
      addEventListener(name, action) { this[name] = action; },
      showModal() { this.open = true; }, close() { this.open = false; },
      focus() {}, setAttribute() {}, removeAttribute() {}, dispatchEvent() {}, dataset:{}
    });
    return fields.get(id);
  }
  const contentWindow = {};
  globalThis.location = location;
  globalThis.history = {replaceState() {}};
  globalThis.window = {crypto, DecompressionStream, addEventListener(name, fn) { listeners[name] = fn; }};
  globalThis.document = {
    getElementById:get, querySelector:() => null, querySelectorAll:() => [],
    createElement:() => ({contentWindow, focus() {}}),
    body:{classList:{add() {}, remove() {}}, append:frame.resolve}
  };
  t.after(() => { delete globalThis.location; delete globalThis.history; delete globalThis.window; delete globalThis.document; });
  await import('../../../docs/reader/reader.js?' + (fragment === 'card' ? 'card' : 'locked'));
  return {get, frame, listeners, contentWindow, location};
}

test('Only the original demo PNG opens the four-photo sample, even after renaming', {timeout:10000}, async t => {
  localAssets(t, {sample:true});
  const {get, frame, listeners} = await mountReader(t, 'card');
  const original = readFileSync(new URL('docs/assets/sunday-rain-card.png', repo));
  const changed = Buffer.from(original);
  changed[100] ^= 1;
  const denied = Promise.withResolvers();
  get('choose').focus = denied.resolve;
  get('file').files = [new File([changed], 'sunday-rain-card.png', {type:'image/png'})];
  get('file').onchange();
  await denied.promise;
  assert.match(get('error').textContent, /No letter data found/);
  assert.equal(get('share').hidden, true);
  assert.equal(fetch.mock.callCount(), 0);

  const file = new File([original], 'renamed.png', {type:'image/png'});
  listeners.drop({preventDefault() {}, dataTransfer:{files:[file]}});
  const {srcdoc} = await frame.promise;
  assert.deepEqual(parseLetter(srcdoc), parseLetter(read('docs/sunday-rain.html')));
  get('share').onclick();
  assert.equal(get('link').value, readerURL + '#sample');
  URL.revokeObjectURL(get('save').href);
});

test('Canceling a correct password keeps Share hidden until the cover accepts a retry', {timeout:10000}, async t => {
  localAssets(t);
  const password = 'rain';
  const fragment = await encodeLetter(interactiveLetterData(letters[0], paper, letters[0].seal), password);
  const {get, frame, listeners, contentWindow, location} = await mountReader(t, fragment);

  // Run the actual generated cover with a local window and real one-use ports.
  const {srcdoc} = await frame.promise;
  const script = /<script>([\s\S]*?)<\/script>/.exec(srcdoc)[1];
  let closed, opened;
  const parent = {postMessage(data, origin, ports) {
    assert.equal(origin, location.origin);
    closed = once(ports[0], 'close');
    listeners.message({data, source:contentWindow, origin:'null', ports});
  }};
  runInNewContext(script, {
    window:{parent, crypto, TextEncoder, TextDecoder, addEventListener() {}},
    document:{getElementById:get, addEventListener() {}, open() {}, close() {}, write(html) { opened = html; }},
    MessageChannel, CustomEvent, matchMedia:() => ({matches:false})
  });
  function submit(value = password) {
    get('open-envelope').click();
    get('letter-password').value = value;
    const opening = get('unlock-form').submit({preventDefault() {}});
    return Promise.all([opening, closed]);
  }
  const canceled = submit();
  get('cancel-unlock').click();
  await canceled;
  assert.equal(opened, undefined);
  assert.equal(get('share').hidden, true);
  get('share').onclick();
  assert.ok(!get('sharing').open);

  await submit('wrong password');
  assert.equal(get('password-dialog').open, true);
  assert.equal(get('share').hidden, true);
  await submit();
  assert.match(opened, /id="letter-body"/);
  assert.equal(get('share').hidden, false);
  get('share').onclick();
  assert.equal(get('link').value, location.href);
  URL.revokeObjectURL(get('save').href);
});

test('HTML and shared payloads recreate the same desktop export, including literal tokens and blank sheets', async t => {
  localAssets(t);
  const album = {...letters[1], polaroids:[polaroid, {...polaroid, sheet:2, caption:''}]};
  for (const [page, seal, effect, fan] of [
    [letters[0], letters[0].seal, 'none', false],
    [album, {...album.seal, emblemPNG}, 'fireworks', true],
    [album, album.seal, 'snow', false],
    [{text:'', polaroids:[{...polaroid, caption:'👩‍💻'.repeat(32)}]}, {...album.seal, text:'👩‍💻'.repeat(24)}, 'snow', false],
    [{text:'', polaroids:[polaroid]}, album.seal, 'butterflies', false],
    [{text:'A & B\n\n> Quoted\n- Listed', formatting:[{location:0, length:5, emphasis:31}]}, album.seal, 'poppers', false]
  ]) {
    const html = await makeInteractiveLetter(page, paper, seal, null, effect, fan);
    assert.equal(html.includes('@font-face{font-family:"Inkrail Cinzel Decorative"'), !seal.emblemPNG);
    const data = interactiveLetterData({...page, privateTitle:'PRIVATE'}, {...paper, deskFinish:'PRIVATE'}, seal, effect, fan);
    const json = JSON.stringify(data);
    assert.ok(!json.includes('PRIVATE') && !json.includes('data:font'));
    assert.deepEqual(parseLetter(html), JSON.parse(json));
    assert.ok(await renderLetter(JSON.parse(json)) === html);
  }
});

test('The Mac demo retains its typeface, captions, fan and gallery, ignoring extra HTML and script', async t => {
  localAssets(t);
  const demo = read('docs/sunday-rain.html');
  const injected = demo.replace('</head>', '<script>throw "UNTRUSTED"</script></head>')
    .replace('<main>', '<img src="https://example.invalid/UNTRUSTED"><main>');
  const data = parseLetter(injected);
  assert.equal(data.mac, true);
  assert.equal(data.fanPhotos, true);
  assert.equal(data.body.split('<figure>').length - 1, 4);
  const result = await renderLetter(data);
  assert.ok(!result.includes('UNTRUSTED'));
  assert.ok(result.includes('--font:"Georgia"') && result.includes('id="photo-fan"'));
  assert.ok(result.includes('id="photo-viewer"') && result.includes('>Sunday rain</figcaption>'));
  assert.deepEqual(parseLetter(result), data);
});

test('Read the older single-page letter and the v0.2 printed emblem', async t => {
  localAssets(t);
  const {seal} = letters[0];
  const html = await makeInteractiveLetter(letters[0], paper, seal);
  const writing = letters[0].expectedWriting[0].join('');
  const older = html.replace(/<div id="letter-body">[\s\S]*?<div id="signature-seal"/,
    () => '<div id="letter-body">' + writing + '</div>\n<div id="signature-seal"');
  assert.deepEqual(parseLetter(older), parseLetter(html));
  const stamped = html.replace('<span></span></span>\n<div class="writing">', '</span>\n<div class="writing">')
    .replace('<span class="imprint">', `<img class="emblem" alt="" src="data:image/png;base64,${emblemPNG}">`);
  assert.equal(parseLetter(stamped).emblemPNG, emblemPNG);
});

test('Reject malformed bodies, styles, image attributes and asset names before fetching', async t => {
  const fetch = t.mock.method(globalThis, 'fetch', () => { throw Error('Unexpected request'); });
  const page = {...letters[0], polaroids:[polaroid]};
  const data = interactiveLetterData(page, paper, page.seal);
  const invalid = /supported Inkrail letter/;
  for (const value of [
    null, {}, {...data, effect:'../other'}, {...data, emblemPNG:'bad")};</style>'},
    {...data, settings:{...data.settings, writingFont:'constructor'}},
    {...data, settings:{...data.settings, seal:{...page.seal, shape:'../../private'}}},
    {...data, settings:{...data.settings, seal:{...page.seal, text:'x'.repeat(100_000)}}},
    {...data, settings:{...data.settings, inkStrength:'1;background:url(x)'}},
    {...data, body:data.body.replace('A heading', '<script>0</script>')},
    {...data, body:data.body.replace('<strong>', '<strong onclick="alert(1)">')},
    {...data, body:data.body.replace('<strong>', '<svg>')},
    {...data, body:data.body.replace('<strong>', '<em>')},
    {...data, body:data.body.replace(polaroid.jpeg, 'x" onerror="alert(1)')},
    {...data, body:data.body.replace(polaroid.jpeg, 'YWJj')},
    {...data, body:data.body.replace('May', '<iframe>')},
    {...data, body:data.body.replace('May', 'y'.repeat(100_000))},
    {...data, body:data.body + '<a href="https://example.invalid">click</a>'}
  ]) await assert.rejects(renderLetter(value), invalid);
  assert.throws(() => parseLetter('arbitrary HTML'), invalid);
  assert.throws(() => parseLetter(read('docs/sunday-rain.html').replace('Dear Mira,', '<img src="x">')), invalid);
  assert.equal(fetch.mock.callCount(), 0);
});
