// The same script runs in the two isolated GTK desks. Keep the controls and
// layout untouched and blur the editor to stop its blinking caret.
const {call} = await import(new URL('bridge.js', document.baseURI).href);
const tick = () => new Promise(resolve => setTimeout(resolve, 100));
while (document.documentElement.dataset.ready !== 'true') await tick();
async function capture(scene) {
    await document.fonts.ready;
    await new Promise(resolve => setTimeout(resolve, 700));
    if (document.querySelector('#notice[open],.s-dot.dirty')) throw Error('Desk did not finish booting');
    await call('export', {body: scene, text: scene, markdown: scene === 'paper'});
    while ((await call('import')).text !== scene) await tick();
}
const editor = document.querySelector('#desk .ink-editor');
if (!editor.textContent.trim()) throw Error('No welcome letter');
editor.blur();
await capture('desk');
document.querySelector('#desk [data-action=settings]').click();
await tick(); // The desk serializes menu commands through its pending action.
if (!document.querySelector('#ip-tab-paper[aria-selected=true]')) throw Error('Paper settings unavailable');
await capture('paper');
