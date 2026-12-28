// Executed inside a temporary copy of the real WebKit desk after windowReady.
void (async () => {
    const query = selector => document.querySelector(selector);
    const command = name => query('#commands [data-command="' + name + '"]').click();
    const editor = query('#desk .ink-editor');
    async function until(predicate) {
        while (!predicate()) {
            if (query('#notice[open]')) throw Error(query('#notice-text').textContent);
            await new Promise(resolve => setTimeout(resolve, 25));
        }
    }
    await until(() => document.documentElement.dataset.ready === 'true');
    const {call} = await import(new URL('bridge.js', document.baseURI).href);
    command('import');
    await until(() => editor.textContent.includes('Imported on Linux.') && !query('.s-dot.dirty'));
    const {pages} = await call('list', {trash: false});
    if (!pages.some(page => page.text.includes('Imported on Linux.'))) throw Error('Import was not saved');

    // The desk serializes these actions, including the asynchronous PDF jobs.
    for (const op of ['export', 'exportMarkdown', 'exportRTF', 'exportPDF', 'exportTextPDF', 'new'])
        command(op);
    await until(() => query('.s-count').textContent === '0' && !query('.s-dot.dirty'));
    editor.focus();
    editor.dispatchEvent(new InputEvent('beforeinput', {
        inputType: 'insertText', data: 'Saved on close!', bubbles: true, cancelable: true
    }));
    // Close before the autosave timer fires. The parent checks the file on disk.
    query('.s-window [aria-label="Close window"]').click();
})().catch(error => {
    console.error(String(error.stack || error));
    document.querySelector('.s-window [aria-label="Close window"]').click();
});
