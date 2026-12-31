// Executed inside the packaged WebKit desk with native choosers pointed at a fresh profile.
const {call} = await import(new URL('bridge.js', document.baseURI).href);
const query = selector => document.querySelector(selector);
function check(ok, message) { if (!ok) throw new Error(message); }
function click(selector) {
    const button = query(selector);
    check(button && !button.disabled, 'Unavailable control: ' + selector);
    button.click();
}
async function until(predicate, description) {
    const deadline = performance.now() + 18000;
    while (!predicate()) {
        const failure = query('#notice[open] #notice-text, #panels dialog[open] .ip-error:not([hidden])');
        if (failure) throw new Error(failure.textContent);
        if (performance.now() > deadline) throw new Error('Timed out waiting for ' + description);
        await new Promise(resolve => setTimeout(resolve, 25));
    }
}
const command = name => click('#commands [data-command="' + name + '"]');
const toolbar = name => click('#desk [data-action="' + name + '"]');
const formSelector = '.ip-dialog[open] .ip-seal-form';
const editor = query('#desk .ink-editor');
function type(text) {
    editor.focus();
    const event = new InputEvent('beforeinput', {
        bubbles: true, cancelable: true, inputType: 'insertText', data: text
    });
    editor.dispatchEvent(event);
    check(event.defaultPrevented, 'Editor did not handle text insertion');
}
function field(selector, value, eventName = 'input') {
    const input = query(selector);
    check(input, 'Missing field: ' + selector);
    input.value = value;
    input.dispatchEvent(new Event(eventName, {bubbles: true}));
}

const windowControls = query('#desk .s-window[role="group"][aria-label="Window"]');
check(windowControls?.querySelector('button[aria-label="Minimize"]') &&
    windowControls.querySelector('button[aria-label="Maximize"], button[aria-label="Restore window"]') &&
    windowControls.querySelector('button[aria-label="Close window"]'), 'Missing accessible window controls');
check(query('#commands [data-command="fullscreen"]')?.textContent.includes('F11'), 'Missing full-screen command');

// Exercise the packaged decoder under WebKitGTK's custom scheme and the desk CSP.
const {readPolaroid} = await import(new URL('polaroid-view.js', document.baseURI).href);
const heic = await (await fetch(new URL('oriented.bin', document.baseURI))).blob();
const polaroid = await readPolaroid(new File([heic], 'photo.HEIC'));
const photo = new Image();
photo.src = 'data:image/jpeg;base64,' + polaroid.jpeg;
await photo.decode();
check(photo.naturalWidth === 64 && photo.naturalHeight === 64, 'Incorrect HEIC crop');
const pixels = document.createElement('canvas').getContext('2d');
pixels.drawImage(photo, 0, 0);
check(pixels.getImageData(16, 16, 1, 1).data[2] > 220, 'Incorrect HEIC orientation');

const {typefaces} = await import(new URL('writing-fonts.js', document.baseURI).href);
const families = new Map(Object.values(typefaces).map(font => [font.family, font.faces]));
for (const [family, definitions] of families) {
    const faces = Array.from(document.fonts).filter(face => face.family.replaceAll('"', '') === 'Inkrail ' + family);
    check(faces.length === definitions.length, 'Missing bundled font styles for ' + family);
    await Promise.all(faces.map(face => face.load()));
    check(faces.every(face => face.status === 'loaded'), 'Bundled typeface did not load: ' + family);
    const notice = await fetch(new URL('assets/' + family.replaceAll(' ', '') + '-OFL.txt', document.baseURI));
    check(notice.ok && (await notice.text()).includes('SIL OPEN FONT LICENSE'), 'Missing font license for ' + family);
}
const sample = await fetch(new URL('assets/key-1.wav', document.baseURI));
check(sample.ok, 'Native asset handler did not serve the typing sound');
const audio = new OfflineAudioContext(1, 1, 44100);
check((await audio.decodeAudioData(await sample.arrayBuffer())).length > 0, 'Typing sound could not be decoded');
const {ambientSounds,scheduleAmbience}=await import(new URL('ambient.js',document.baseURI));
check(ambientSounds.length===6 && query('[data-action=toggleAmbient][aria-pressed=false]'), 'Expected six ambient sounds, off at launch');
const scenes=await (await fetch(new URL('assets/ambient-scenes.json',document.baseURI))).json();
for (const [id] of ambientSounds) {
    const response=await fetch(new URL('assets/ambient-'+id+'.wav',document.baseURI));
    check(response.ok, 'Cannot load ambience: '+id);
    const context=new OfflineAudioContext(2,22050*8,22050);
    const buffer=await context.decodeAudioData(await response.arrayBuffer());
    const fill=scheduleAmbience(context,buffer,scenes[id],context.destination);
    fill(12);
    const mix=await context.startRendering();
    check(mix.getChannelData(0).subarray(-22050).some(x=>Math.abs(x)>.001), 'Silent ambience: '+id);
}

command('import');
await until(() => editor.textContent.includes('Imported on Linux.'), 'native Markdown import');
command('new');
await until(() => query('.s-count').textContent === '0', 'empty new letter');
type('Inkrail on ');
// Simulate WebKit removing a paragraph in a native edit that bypasses beforeinput.
editor.firstElementChild.remove();
editor.dispatchEvent(new InputEvent('input', {bubbles: true, inputType: 'deleteContentBackward'}));
check(editor.textContent === 'Inkrail on ', 'Native input lost the rendered line');
type('Linux');
check(editor.textContent === 'Inkrail on Linux', 'Native input lost the writing caret');
editor.dispatchEvent(new KeyboardEvent('keydown', {key: 'a', ctrlKey: true, bubbles: true, cancelable: true}));
toolbar('bold');
toolbar('seal');
await until(() => query(formSelector), 'seal editor');
check(!query(formSelector + ' [name=effect]'), 'Letter effects appeared outside export');
field(formSelector + ' input[type=text]', 'Linux desk');
const [shape, color] = query(formSelector).querySelectorAll('select');
shape.value = 'scalloped';
shape.dispatchEvent(new Event('change'));
color.value = 'plum';
color.dispatchEvent(new Event('change'));
click(formSelector + ' [type=submit]');
await until(() => !query(formSelector), 'applying seal');
command('save');
await until(() => !query('.s-dot.dirty'), 'saved letter');
const pages = (await call('list', {trash: false})).pages;
const edited = pages.find(p => p.text === 'Inkrail on Linux');
const imported = pages.find(p => p.text.includes('Imported on Linux.'));
check(edited?.formatting?.some(span => span.location === 0 && span.length === edited.text.length && span.emphasis === 1),
    'Bold formatting was lost');
check(edited.seal?.text === 'Linux desk' && edited.seal?.color === 'plum' && imported, 'Saved seal or import was lost');

toolbar('addPage');
toolbar('addPage');
type('Another sheet');
check(query('.s-page-number').textContent === 'Page 3 of 3' && query('#desk .ink-seal')?.textContent === 'Linux desk',
    'Seal missing from final sheet');
toolbar('previousPage');
check(!editor.textContent && !query('#desk .ink-seal') && !query('[data-action=removePage]').disabled,
    'Blank middle page contains text or wax');
toolbar('previousPage');
check(editor.textContent === 'Inkrail on Linux' && query('[data-action=removePage]').disabled, 'First sheet lost while paging');

toolbar('night');
toolbar('focus');
await until(() => query('#desk .ink-desk__shell[data-focus=true][data-night=true]'), 'night and focus mode');
toolbar('focus');
toolbar('settings');
await until(() => query('#ip-tab-paper[aria-selected=true]'), 'paper settings');
click('#ip-tab-updates');
await until(() => query('.ip-update-actions button:not([hidden])')?.textContent === 'Check for Updates', 'local update controls');
const info = await call('appInfo');
check(!info.store && info.version && query('.ip-update-version').textContent === info.version, 'Missing installed release version');
click('#ip-tab-paper');
click('[data-choice-key=paper][data-choice-val=cream]');
click('[data-choice-key=paperTexture][data-choice-val=smooth]');
check(!query('[data-bind=textureStrength]'), 'Smooth paper still shows texture detail');
click('[data-choice-key=paperTexture][data-choice-val=classic]');
click('[data-choice-key=marginStyle][data-choice-val=botanical]');
click('[data-choice-key=paperEmbossing][data-choice-val=sunburst]');
click('#ip-tab-machine');
click('[data-choice-key=mechanismStyle][data-choice-val=classic]');
// Keep this headless fixture silent while checking scene-to-sound selection.
click('#ip-tab-sound');
field('[data-bind=ambientVolume]', '0');
click('#ip-tab-desk');
for (const name of ['fireplace', 'rainyWindow']) {
    click('[data-scene="' + name + '"]');
    check(query('[data-choice-key=deskFinish][aria-pressed=true]')?.dataset.choiceVal === name &&
        query('[data-choice-key=deskAccent][aria-pressed=true]')?.dataset.choiceVal === 'none',
        'Desk preset did not select ' + name);
    await until(() => query('#desk .ink-desk__shell')?.dataset.finish === name &&
        query('.ip-preview-desk .ink-desk__shell')?.dataset.finish === name, name + ' on desk and preview');
    const room = query('#desk .ink-desk__scene').getBoundingClientRect();
    const opening = query('#desk .ink-desk__opening').getBoundingClientRect();
    const page = query('#desk .ink-desk__paper').getBoundingClientRect();
    const left = name === 'fireplace' ? room.left : page.right;
    const right = name === 'fireplace' ? page.left : room.right;
    const exposed = Math.min(right, opening.right) - Math.max(left, opening.left);
    check(opening.width > 0 && opening.height > 0 && right > left &&
          exposed >= .6 * Math.min(right-left, opening.width), name + ' opening is hidden by the paper');
    click('#ip-tab-sound');
    check(query('[data-bind=ambientSound]').value === (name === 'fireplace' ? 'fire' : 'rain') &&
          query('[data-action=toggleAmbient][aria-pressed=false]'), name + ' should select ambience and respect mute');
    click('#ip-tab-desk');
}
for (const file of ['desk-fireplace.png', 'desk-fire-1.webp', 'desk-fire-2.webp', 'desk-hearth.bin', 'desk-hearth-study.png',
                    'desk-rainy-window.png', 'desk-rain-study.png']) {
    const response = await fetch(new URL('assets/' + file, document.baseURI));
    check(response.ok && (await response.blob()).size > 0, 'Missing desk asset ' + file);
}
click('[data-choice-key=deskFinish][data-choice-val=walnut]');
click('[data-choice-key=deskAccent][data-choice-val=envelope]');
click('.ip-dialog[open] .ip-header button');
await until(() => query('#desk .ink-desk__shell[data-finish=walnut] .ink-desk__margin-art')?.childElementCount,
    'updated desk finish and printed margin artwork');

command('export');
command('exportMarkdown');
command('exportRTF');
command('exportTextPDF');
command('exportPDF');
for (const protect of [false, true]) {
    // File commands are serialized. Reaching this form means the preceding
    // native file operation finished, including WebKit's asynchronous print.
    command('exportInteractive');
    await until(() => query(formSelector), 'interactive export');
    check(query(formSelector + ' input[type=text]').value === 'Linux desk', 'Seal missing from export form');
    const effect = formSelector + ' [name=effect]';
    check(query(effect)?.value === 'none', 'Each export should start without an effect');
    check(Array.from(query(effect).options, option => option.value).join() === 'none,butterflies,poppers,snow,fireworks',
        'Unexpected letter effect choices');
    field(effect, 'poppers', 'change');
    const submit = query(formSelector + ' [type=submit]');
    check(submit.form.elements.destination.value === 'html' && submit.textContent === 'Save HTML file…',
        'Expected an HTML file by default');
    if (protect) {
        click(formSelector + ' [name=protectLetter]');
        field(formSelector + ' [name=password]', 'Inkrail test password');
        for (const [destination, action] of [['readerLink', 'Copy reader link'], ['qrCard', 'Preview QR card…'], ['html', 'Save HTML file…']]) {
            click(formSelector + ' [name=destination][value=' + destination + ']');
            check(submit.disabled && submit.textContent === action, 'Expected a disabled ' + action + ' until confirmation');
        }
        field(formSelector + ' [name=confirmPassword]', 'Inkrail test password');
    }
    click(formSelector + ' [type=submit]');
    await until(() => !query(formSelector), 'saving interactive HTML');
}

// Exercise compression and the native chooser without touching the user's clipboard.
const {encodeLetter}=await import(new URL('share.js',document.baseURI));
const {interactiveLetterData}=await import(new URL('interactive-letter.js',document.baseURI));
const {makeQRCard}=await import(new URL('qr-card.js',document.baseURI));
const {base64Blob}=await import(new URL('letter-template.js',document.baseURI));
const {defaults}=await import(new URL('defaults.js',document.baseURI));
const data=interactiveLetterData({text:'Desk test',polaroids:[polaroid]},defaults,
    {text:'Linux desk',color:'forest',shape:'round'},'snow');
const fragment=await encodeLetter(data);
check(await call('saveReaderFile','inkrail:'+fragment), 'Reader file export failed');
const {png}=await makeQRCard(fragment,{...data.settings.seal,emblemPNG:data.emblemPNG});
check(await call('saveQRCard',await base64Blob(png)), 'QR card export failed');

toolbar('library');
const rowAction = name => '[data-row-action="' + name + '"][data-page="' + imported.id + '"]';
await until(() => query(rowAction('trash')), 'imported letter in the box');
click(rowAction('trash'));
click('.ip-subdialog[open] [type=submit]');
await until(() => !query('.ip-subdialog[open]') && !query(rowAction('trash')), 'moving imported letter to trash');
click('.ip-library-footer > button');
await until(() => query(rowAction('restore')) && !query(rowAction('restore')).disabled, 'recently deleted letter');
click(rowAction('restore'));
await until(() => !query(rowAction('restore')), 'restored imported letter');
click('.ip-dialog[open] .ip-header button');

toolbar('settings');
await until(() => query('#ip-tab-storage'), 'storage settings');
click('#ip-tab-storage');
click('.ip-storage-actions .ip-emphasis');
await until(() => query('.ip-path')?.textContent.endsWith('/smoke/library'), 'relocated library');
click('.ip-dialog[open] .ip-header button');

// Return immediately after editing. Only the normal native close handshake can
// guarantee this last change reaches the relocated library before process exit.
toolbar('nextPage');
toolbar('nextPage');
check(editor.textContent === 'Another sheet', 'Export changed the active sheet or writing');
editor.focus();
getSelection().selectAllChildren(editor);
getSelection().collapseToEnd();
type('!');
check(editor.textContent.endsWith('!'), 'Missing last edit before close');
