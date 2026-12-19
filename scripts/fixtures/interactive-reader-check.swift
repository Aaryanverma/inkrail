import AppKit
import WebKit

private enum ReaderMode: String { case preview, interactive, protected }

// Exercise the same local HTML file a recipient opens, with a temporary WebKit data store.
@MainActor private final class ReaderCheck: NSObject, WKNavigationDelegate {
    let view: WKWebView
    let window: NSWindow
    let mode: ReaderMode
    private enum Stage { case loading, opening, reloading }
    private var stage = Stage.loading

    init(mode: ReaderMode) {
        self.mode = mode
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        // The host can still inspect the rendered DOM when WebKit blocks page scripts.
        configuration.defaultWebpagePreferences.allowsContentJavaScript = mode != .preview
        view = WKWebView(frame: NSRect(x: 0, y: 0, width: 390, height: 760), configuration: configuration)
        window = NSWindow(contentRect: view.bounds, styleMask: .borderless, backing: .buffered, defer: false)
        super.init()
        window.contentView = view
        view.navigationDelegate = self
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        switch stage {
        case .loading:
            stage = .opening
            let script = mode == .protected ? Self.openProtectedLetter : Self.checkStationery
            view.callAsyncJavaScript(Self.helpers + "\n" + script, arguments: ["preview": mode == .preview],
                                     in: nil, in: .page) { result in
                if case .failure(let error) = result { print("Reader (\(self.mode)): \(error)"); exit(1) }
                if self.mode != .protected {
                    print("Reader (\(self.mode)) preserves stationery and wax at phone width.")
                    exit(0)
                }
                self.stage = .reloading
                self.view.reload()
            }
        case .opening:
            break
        case .reloading:
            view.evaluateJavaScript("""
                document.querySelector('#open-envelope') instanceof HTMLButtonElement &&
                !document.querySelector('#password-dialog').open &&
                !document.querySelector('#letter-body')
                """) { value, error in
                    guard value as? Bool == true else {
                        print("Reload did not restore the locked envelope. \(String(describing: error))"); exit(1)
                    }
                    print("Protected reader prompts at the seal, keeps it intact on a wrong password, unfolds on authentication, and relocks on reload.")
                    exit(0)
                }
        }
    }

    private static let helpers = """
        const get = id => document.getElementById(id);
        function check(condition, message) { if (!condition) throw new Error(message); }
        async function checkHandwriting() {
            const faces = await document.fonts.load('18px "La Belle Aurore"');
            check(faces.length === 1 && faces[0].status === 'loaded' &&
                  getComputedStyle(get('letter-body')).fontFamily.includes('La Belle Aurore'),
                  'The reader must load the embedded handwriting font offline.');
        }
        async function waitFor(condition, message) {
            const end = performance.now() + 8000;
            while (!condition() && performance.now() < end) await new Promise(resolve => setTimeout(resolve, 30));
            check(condition(), message);
        }
        async function checkOpening() {
            const root = document.documentElement;
            const effect = root.dataset.effect;
            const reduced = matchMedia('(prefers-reduced-motion: reduce)').matches;
            if (reduced) {
                check(root.dataset.phase === 'open', 'Reduced motion must reveal the letter immediately.');
            } else {
                check(root.dataset.phase === 'opening' && getComputedStyle(get('reading-view')).animationName === 'arrive',
                      'Every letter should use the classic unfold.');
                check(!get('letter-effect'), 'The effect must wait until the letter has unfolded.');
                await waitFor(() => root.dataset.phase === 'open', 'The animation must finish opening the letter.');
            }
            check(document.activeElement === get('letter'), 'The open letter should receive reading focus.');
            const canvas = get('letter-effect');
            if (reduced || effect === 'none') {
                check(!canvas, 'Reduced motion and plain letters should skip effects.');
            } else {
                check(canvas instanceof HTMLCanvasElement && canvas.offsetWidth && canvas.offsetHeight &&
                      canvas.getAttribute('aria-hidden') === 'true' && getComputedStyle(canvas).pointerEvents === 'none',
                      'The ' + effect + ' effect must be visible without intercepting input.');
                await waitFor(() => !get('letter-effect'), 'The ' + effect + ' effect must clear itself.');
            }
        }
        """

    private static let checkStationery = """
        const root = document.documentElement;
        const emblem = get('signature-seal').querySelector('img.emblem');
        check(!get('letter-effect'), 'Previews and closed envelopes should have no effects.');
        if (preview) {
            check(!root.hasAttribute('data-phase'), 'The preview must work without running page scripts.');
        } else {
            check(root.dataset.phase === 'closed' && get('open-letter').offsetWidth > 0 && !get('reading-view').offsetWidth,
                  'An interactive letter must start with a sealed envelope.');
            const halves = get('open-letter').querySelectorAll('.seal-half .wax-face');
            const printed = get('signature-seal').querySelector('.wax-face');
            check(halves.length === 2 && [...halves].every(node => node.isEqualNode(printed)),
                  'Both halves of the opening seal need the printed mark.');
            get('sound-toggle').click();
            get('open-letter').click();
            await checkOpening();
        }
        check(!get('cover').offsetWidth && get('letter-body').offsetWidth && get('letter-body').textContent.includes('Zoë'),
              'The letter should be readable with no envelope covering it.');
        check(root.scrollWidth <= root.clientWidth, 'The letter must fit a phone without horizontal scrolling.');
        const sheets = [...get('letter-body').querySelectorAll('.sheet')];
        check(sheets.length === (location.pathname.endsWith('/pages-check.html') ? 5 : 1), 'Unexpected sheet count.');
        check(sheets.every(node => getComputedStyle(node).backgroundColor === 'rgb(229, 215, 183)'), 'Missing cream paper.');
        check(sheets.every(node => getComputedStyle(node, '::before').backgroundSize.startsWith('480px')), 'Missing cotton texture.');
        check(sheets.every((node, index) => !index || node.offsetHeight &&
              node.getBoundingClientRect().top > sheets[index-1].getBoundingClientRect().bottom),
              'Each sheet needs its own visible space, even when blank.');
        check(sheets.at(-1).contains(get('signature-seal')), 'The signature belongs on the last sheet.');
        const writing = getComputedStyle(get('letter-body'));
        check(writing.color === 'rgb(33, 61, 87)' && writing.fontSize === '18px',
              'The ink and typeface must match the chosen stationery.');
        if (root.dataset.font === 'laBelleAurore') await checkHandwriting();
        else check(writing.fontFamily.includes('Georgia'), 'Missing Georgia.');
        const margins = [...document.querySelectorAll('.margin')];
        check(margins.length === 2 * sheets.length && margins.every(node => node.offsetWidth && getComputedStyle(node).backgroundImage !== 'none'),
              'Both botanical borders should be visible on every sheet.');
        const mark = document.querySelector('.emboss');
        check(mark.offsetWidth && getComputedStyle(mark, '::before').content.includes('IR'), 'Missing maker’s mark.');
        const faces = document.querySelectorAll('#signature-seal .wax-face');
        check(faces.length === 1 && faces[0].offsetWidth && getComputedStyle(faces[0]).backgroundImage !== 'none' &&
              getComputedStyle(faces[0]).backgroundPosition === (emblem ? '100% 50%' : '100% 100%'),
              'Expected one plum seal with the selected shape.');
        const imprint = faces[0].querySelector('.imprint');
        check(get('seal-caption').offsetWidth <= 1, 'The accessible caption should stay hidden.');
        if (emblem) {
            check(emblem.naturalWidth && emblem.offsetWidth && getComputedStyle(emblem).objectFit === 'contain' &&
                  getComputedStyle(imprint).display === 'none' && get('seal-caption').textContent.includes('Personal emblem'),
                  'The personal emblem should replace the inscription and ornaments.');
        } else {
            check(imprint.textContent === '</script> & ✉️', 'Missing printed inscription.');
        }
        """

    private static let openProtectedLetter = """
        const envelope = get('open-envelope'), dialog = get('password-dialog'), password = get('letter-password');
        check(envelope instanceof HTMLButtonElement && !envelope.disabled && envelope.getBoundingClientRect().width > 0,
              'The sealed envelope must be an available, keyboard-accessible button.');
        check(!dialog.open && !get('letter-body'), 'The recipient should see only the envelope.');
        get('sound-toggle').click();
        envelope.focus();
        envelope.click();
        check(dialog.open && document.activeElement === password, 'Activating the envelope must focus the password field.');
        password.value = 'canceled input';
        get('cancel-unlock').click();
        await waitFor(() => !dialog.open && document.activeElement === envelope && password.value === '',
                      'Cancel must clear the password and return focus to the envelope.');
        envelope.click();
        const cover = get('cover');
        const reducedMotion = matchMedia('(prefers-reduced-motion: reduce)').matches;
        let sawSealedFeedback = false;
        const feedback = new MutationObserver(() => {
            if (cover.dataset.sealState === 'resisting') {
                sawSealedFeedback = !dialog.open && !get('letter-body') && get('seal-art').isConnected;
            }
        });
        feedback.observe(cover, {attributes:true, attributeFilter:['data-seal-state']});
        password.value = 'wrong password';
        get('show-password').click();
        get('unlock-form').requestSubmit();
        await waitFor(() => dialog.open && password.getAttribute('aria-invalid') === 'true',
                      'A wrong password must return to the prompt.');
        feedback.disconnect();
        check(reducedMotion || sawSealedFeedback, 'The seal must visibly resist before the retry prompt appears.');
        check(cover.dataset.sealState !== 'resisting' && !get('letter-body'), 'The letter must remain closed for retry.');
        check(document.activeElement === password && password.value === '' && password.type === 'password' &&
              !password.readOnly && !get('unlock-letter').disabled && get('unlock-status').textContent.trim(),
              'Retry must explain the failure and focus a fresh masked password field.');
        password.value = 'little blue cup at dawn';
        password.dispatchEvent(new Event('input', {bubbles:true}));
        get('unlock-form').requestSubmit();
        await waitFor(() => get('reading-view'),
                      'Authenticating must unfold the letter without a second envelope click.');
        await checkOpening();
        const sheets = get('letter-body').querySelectorAll('.sheet');
        check(sheets.length === 2 && sheets[0].textContent.includes('Dear Mira') &&
              sheets[1].textContent.includes('The kettle is on.') && sheets[1].contains(get('signature-seal')),
              'One unlock should reveal every sheet in order with the signature at the end.');
        await checkHandwriting();
        check(get('sound-toggle').getAttribute('aria-pressed') === 'false', 'Muting the envelope must carry through the reveal.');
        check(!performance.getEntriesByType('resource').some(entry => /^https?:/.test(entry.name)),
              'Opening the exported file must work without remote resources.');
        """
}

@main private enum RunReaderCheck {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let check = ReaderCheck(mode: ReaderMode(rawValue: CommandLine.arguments[2])!)
        let file = URL(fileURLWithPath: CommandLine.arguments[1])
        check.view.loadFileURL(file, allowingReadAccessTo: file)
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { print("Reader check timed out."); exit(1) }
        withExtendedLifetime(check) { app.run() }
    }
}
