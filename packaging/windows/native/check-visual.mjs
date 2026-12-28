// Node 24 on Windows. Compare an extracted managed build and the local
// Win32 preview with the same WebView2 runtime, DPI, assets and profile data.
import { spawn, spawnSync } from 'node:child_process';
import { once } from 'node:events';
import { access, cp, mkdir, mkdtemp, rm, writeFile } from 'node:fs/promises';
import { createServer } from 'node:net';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';

if (process.platform !== 'win32' || !process.argv[2]) {
    throw new Error('Use node packaging/windows/native/check-visual.mjs <managed Inkrail.exe> on Windows.');
}
const managed = resolve(process.argv[2]);
const root = resolve(import.meta.dirname, '../../..');
const preview = join(root, 'dist/native-windows');
const output = join(root, '.build/native-windows/parity');
const fixture = {
    id: 'DC4CCC99-0139-4CE6-A6B2-3A06CBCD9307',
    createdAt: '2025-04-01T12:00:00Z',
    modifiedAt: '2025-04-01T12:30:00Z',
    text: 'Dear friend,\n\nI saved a place by the window.',
    formatting: [{ location: 0, length: 4, emphasis: 1 }]
};

async function seed(profile) {
    const letters = join(profile, 'Library/Letters');
    await mkdir(letters, { recursive: true });
    await mkdir(join(profile, 'Library/Recently Deleted'));
    await writeFile(join(letters, fixture.id + '.json'), JSON.stringify(fixture));
    await writeFile(join(profile, 'preferences.json'), JSON.stringify({
        selectedID: fixture.id, preferences: { soundEnabled: false, deskFinish: 'charcoal' }
    }));
}

async function testPort() {
    const server = createServer().listen(0, '127.0.0.1');
    await once(server, 'listening');
    const { port } = server.address();
    server.close();
    await once(server, 'close');
    return port;
}

async function connect(port, child) {
    for (let attempt = 0; attempt < 150; attempt++) {
        if (child.exitCode !== null) throw new Error('Inkrail exited before the desk loaded.');
        const pages = await fetch('http://127.0.0.1:' + port + '/json/list', {
            redirect: 'error', signal: AbortSignal.timeout(2000)
        }).then(response => response.json()).catch(() => []);
        const page = pages.find(p => p.type === 'page' &&
            p.url.split('#')[0] === 'https://inkrail.invalid/index.html');
        if (page) {
            const url = new URL(page.webSocketDebuggerUrl);
            if (url.protocol !== 'ws:' || !['localhost', '127.0.0.1'].includes(url.hostname) ||
                Number(url.port) !== port) throw new Error('Unexpected WebView2 test endpoint.');
            const socket = new WebSocket(url);
            await once(socket, 'open', { signal: AbortSignal.timeout(5000) });
            return socket;
        }
        await delay(200);
    }
    throw new Error('Could not reach the temporary WebView2 desk.');
}

function devtools(socket) {
    let seq = 0;
    function call(method, params = {}) {
        const id = ++seq;
        return new Promise((resolve, reject) => {
            const timer = setTimeout(() => {
                socket.removeEventListener('message', receive);
                reject(new Error('Timed out waiting for ' + method));
            }, 15000);
            function receive({ data }) {
                const response = JSON.parse(data);
                if (response.id !== id) return;
                clearTimeout(timer);
                socket.removeEventListener('message', receive);
                if (response.error) reject(new Error(response.error.message));
                else resolve(response.result);
            }
            socket.addEventListener('message', receive);
            socket.send(JSON.stringify({ id, method, params }));
        });
    }
    async function evaluate(fn, ...args) {
        const response = await call('Runtime.evaluate', {
            expression: '(' + fn + ')(...' + JSON.stringify(args) + ')',
            returnByValue: true, awaitPromise: true
        });
        if (response.exceptionDetails) throw new Error(response.exceptionDetails.exception?.description ||
                                                       response.exceptionDetails.text);
        return response.result.value;
    }
    return { call, evaluate };
}

async function capture(cdp, host, scene) {
    await cdp.evaluate(async scene => {
        const selector = scene === 'desk' ? '.ink-editor .ink-bold' : '#ip-tab-paper[aria-selected=true]';
        for (let wait = 0; !document.querySelector(selector); wait++) {
            if (wait >= 100) throw new Error('Missing ' + selector);
            await new Promise(resolve => setTimeout(resolve, 50));
        }
        await document.fonts.ready;
        await Promise.all([...document.images]
            .filter(image => image.currentSrc || image.getAttribute('src'))
            .map(image => image.decode()));
        await new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(resolve)));
    }, scene);
    await cdp.call('Input.dispatchMouseEvent', { type: 'mouseMoved', x: -1, y: -1 });
    let previous;
    for (let attempt = 0; attempt < 12; attempt++) {
        await delay(150);
        const { data } = await cdp.call('Page.captureScreenshot', { format: 'png' });
        if (data === previous) {
            await writeFile(join(output, host + '-' + scene + '.png'), Buffer.from(data, 'base64'));
            return data;
        }
        previous = data;
    }
    throw new Error(host + ' ' + scene + ' did not settle into a static frame.');
}

// Decode the PNGs in WebView2 so PNG compression and metadata do not count
// as visual differences. Compare every pixel, including the full viewport.
async function pixelDifference(before, after) {
    const images = await Promise.all([before, after].map(async png => {
        const image = new Image();
        image.src = 'data:image/png;base64,' + png;
        await image.decode();
        const { width, height } = image;
        const ctx = new OffscreenCanvas(width, height).getContext('2d');
        ctx.drawImage(image, 0, 0);
        return { width, height, pixels: new Uint32Array(ctx.getImageData(0, 0, width, height).data.buffer) };
    }));
    const [a, b] = images;
    if (a.width !== b.width || a.height !== b.height) throw new Error('Different viewport dimensions');
    let count = 0;
    for (let i = 0; i < a.pixels.length; i++) if (a.pixels[i] !== b.pixels[i]) count++;
    return count;
}

async function run(work, host, reference) {
    const native = host === 'native';
    const profile = join(work, native ? 'preview-profile' : 'managed-profile');
    await seed(profile);
    const port = await testPort();
    const environment = { ...process.env };
    // Only the temporary child gets a debugging endpoint. The normal preview
    // has no QA command line and never receives a developer's profile here.
    if (native) environment.WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS =
        '--remote-debugging-address=127.0.0.1 --remote-debugging-port=' + port;
    const child = spawn(native ? join(work, 'Inkrail.exe') : managed,
        native ? [] : ['-data', profile, '-qa-port', String(port)], { env: environment, cwd: work, stdio: 'ignore' });
    await once(child, 'spawn');
    let socket;
    try {
        socket = await connect(port, child);
        const cdp = devtools(socket);
        for (let i = 0; !await cdp.evaluate(() => document.documentElement?.dataset.ready === 'true'); i++) {
            if (i >= 100) throw new Error('Editor startup timed out.');
            await delay(100);
        }
        await cdp.call('Emulation.setEmulatedMedia', {
            features: [{ name: 'prefers-reduced-motion', value: 'reduce' }]
        });
        await cdp.evaluate(() => {
            const style = document.createElement('style');
            style.textContent = '*,*::before,*::after{animation:none!important;transition:none!important;caret-color:transparent!important}';
            document.head.append(style);
        });
        const captures = { desk: await capture(cdp, host, 'desk') };
        await cdp.evaluate(() => document.querySelector('#desk [data-action=settings]').click());
        captures.settings = await capture(cdp, host, 'settings');
        if (captures.desk === captures.settings) throw new Error(host + ' settings did not render.');
        if (reference) {
            let differences = 0;
            for (const [scene, data] of Object.entries(captures)) {
                const count = await cdp.evaluate(pixelDifference, reference[scene], data);
                console.log(scene, count, 'different pixels');
                differences += count;
            }
            if (differences) throw new Error('See the comparison screenshots in ' + output);
        }
        return captures;
    } finally {
        socket?.close();
        if (child.exitCode === null) {
            const closed = once(child, 'exit', { signal: AbortSignal.timeout(15000) });
            spawnSync('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command',
                '[Diagnostics.Process]::GetProcessById(' + child.pid + ').CloseMainWindow()']);
            await closed.catch(() => child.kill());
        }
        if (child.exitCode !== 0) throw new Error(host + ' did not close cleanly.');
    }
}

await access(managed);
await mkdir(output, { recursive: true });
const work = await mkdtemp(join(tmpdir(), 'Inkrail-visual-'));
try {
    // Copy only known binaries and editor files. Exclude all local profiles.
    for (const file of ['Inkrail.exe', 'inkrail_core.dll', 'WebView2Loader.dll', 'ui']) {
        await cp(join(preview, file), join(work, file), { recursive: true });
    }
    const reference = await run(work, 'managed');
    await run(work, 'native', reference);
    console.log('WebView2 desktop and settings pixels match. Screenshots in', output);
} finally {
    await rm(work, { recursive: true, force: true, maxRetries: 10, retryDelay: 150 });
}
