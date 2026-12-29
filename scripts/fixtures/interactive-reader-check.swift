import AppKit
import WebKit

private enum ReaderMode: String { case preview, interactive, protected, desktop }

// Exercise the same local HTML file a recipient opens, with a temporary WebKit data store.
@MainActor private final class ReaderCheck: NSObject, WKNavigationDelegate {
    let view: WKWebView
    let window: NSWindow
    let mode: ReaderMode
    private enum Stage { case loading, opening, reloading }
    private var stage = Stage.loading
    private static let phone = NSSize(width: 390, height: 760)
    private static let desktop = NSSize(width: 1280, height: 824)

    init(mode: ReaderMode) {
        self.mode = mode
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        // Test the actual embedded track muted, without requiring a physical click in the harness.
        configuration.mediaTypesRequiringUserActionForPlayback = []
        // The host can still inspect the rendered DOM when WebKit blocks page scripts.
        configuration.defaultWebpagePreferences.allowsContentJavaScript = mode != .preview
        let size = mode == .desktop ? Self.desktop : Self.phone
        view = WKWebView(frame: NSRect(origin: .zero, size: size), configuration: configuration)
        window = NSWindow(contentRect: view.bounds, styleMask: .borderless, backing: .buffered, defer: false)
        super.init()
        window.contentView = view
        view.navigationDelegate = self
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        switch stage {
        case .loading:
            stage = .opening
            if mode == .desktop {
                checkPhotoLayout(wide: true)
                return
            }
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

    // Resize the open letter without reloading so stale positions from the fan
    // can't be hidden by a second run of the opening animation.
    private func checkPhotoLayout(wide: Bool) {
        let size = wide ? Self.desktop : Self.phone
        window.setContentSize(size)
        view.callAsyncJavaScript(Self.helpers + "\n" + Self.photoLayout,
                                 arguments: ["wide": wide, "width": size.width, "height": size.height],
                                 in: nil, in: .page) { result in
            if case .failure(let error) = result { print("Photo layout (\(size)): \(error)"); exit(1) }
            if wide {
                self.checkPhotoLayout(wide: false)
            } else {
                print("Four captioned Polaroids land beside the letter and return to the sheet at phone width.")
                exit(0)
            }
        }
    }

    private static let photoLayout = """
        await waitFor(() => innerWidth === width && innerHeight === height, 'The reader did not reach the requested size.');
        if (wide) {
            get('sound-toggle').click();
            get('open-letter').click();
            await checkOpening();
            scrollTo(0, 0); // checkOpening scrolled down to verify the credit.
        }
        const root = document.documentElement;
        const prints = [...get('letter-body').querySelectorAll('.polaroids figure')];
        const captions = ['Sunday rain', 'Your desk', 'The last log', 'A quiet evening'];
        check(prints.length === captions.length, 'The open letter should retain all four original prints.');
        await Promise.all(prints.map(print => print.querySelector('img').decode()));
        await document.fonts.ready;
        check(root.scrollWidth <= root.clientWidth, 'Photos caused horizontal page scrolling.');
        const sheet = get('letter-body').querySelector('.sheet').getBoundingClientRect();
        const boxes = prints.map(print => print.getBoundingClientRect());
        let left = 0, right = 0;
        for (const [i, box] of boxes.entries()) {
            const caption = prints[i].querySelector('figcaption');
            check(caption?.textContent === captions[i] && caption.offsetHeight, 'Missing caption on print ' + i);
            check(box.width && box.height && box.left >= 0 && box.right <= root.clientWidth &&
                  box.top + scrollY >= 0 && box.bottom + scrollY <= root.scrollHeight,
                  'A print extends beyond the document at ' + width + 'px.');
            for (const other of boxes.slice(0, i)) {
                check(other.bottom <= box.top || other.top >= box.bottom || other.right <= box.left || other.left >= box.right,
                      'Settled prints overlap at ' + width + 'px.');
            }
            if (wide) {
                check(box.top >= 0 && box.bottom <= root.clientHeight, 'Desktop print ' + i + ' is outside the viewport.');
                if (box.right <= sheet.left) left++;
                else if (box.left >= sheet.right) right++;
                else throw new Error('Desktop print ' + i + ' covers the paper.');
            } else {
                check(box.left >= sheet.left && box.right <= sheet.right &&
                      box.top >= document.querySelector('.writing').getBoundingClientRect().bottom &&
                      box.bottom <= get('signature-seal').getBoundingClientRect().top,
                      'A phone print must sit inside the sheet between the writing and seal.');
            }
        }
        if (wide) check(left && right, 'Desktop prints should occupy both sides of the sheet.');
        await checkPhotoViewer(1);
        """

    private static let helpers = """
        const get = id => document.getElementById(id);
        function check(condition, message) { if (!condition) throw new Error(message); }
        async function checkHandwriting() {
            const faces = await document.fonts.load('18px "La Belle Aurore"');
            check(faces.length === 1 && faces[0].status === 'loaded' &&
                  getComputedStyle(get('letter-body')).fontFamily.includes('La Belle Aurore'),
                  'The reader must load the embedded handwriting font offline.');
        }
        async function checkBackground(style, format, width, height) {
            const url = style.backgroundImage.slice(4, -1).replace(/^["']|["']$/g, '');
            check(url.startsWith('data:image/' + format + ';base64,'), 'Missing embedded ' + format + ' background.');
            const image = new Image();
            image.src = url;
            await image.decode();
            check(image.naturalWidth === width && image.naturalHeight === height,
                  'Unexpected dimensions for the ' + format + ' background.');
        }
        const now = performance.now.bind(performance);
        async function waitFor(condition, message) {
            const end = now() + 8000;
            while (!condition() && now() < end) await new Promise(resolve => setTimeout(resolve, 30));
            check(condition(), message);
        }
        async function checkPhotoViewer(index) {
            const prints = [...get('letter-body').querySelectorAll('.polaroids figure')];
            const trigger = prints[index]?.querySelector('button');
            check(trigger && prints[index + 1], 'Expected an interactive print and a following photo.');
            trigger.scrollIntoView({block:'center'});
            const box = prints[index].querySelector('img').getBoundingClientRect();
            const hit = document.elementFromPoint(box.left + box.width / 2, box.top + box.height / 2);
            check(trigger.contains(hit), 'A tap on the picture should reach its viewer button.');
            const x = scrollX, y = scrollY;
            trigger.focus({preventScroll:true});
            trigger.click();
            const viewer = get('photo-viewer');
            check(viewer instanceof HTMLDialogElement && viewer.open && viewer.contains(document.activeElement),
                  'The selected print should open a focused photo dialog.');
            async function checkPhoto(i) {
                const src = prints[i].querySelector('img').src;
                const text = prints[i].querySelector('figcaption')?.textContent ?? '';
                await waitFor(() => viewer.querySelector('img')?.src === src &&
                              (viewer.querySelector('figcaption')?.textContent ?? '') === text,
                              'The viewer must show the image and caption for photo ' + (i + 1));
                const image = viewer.querySelector('img');
                await image.decode();
                check(image.offsetWidth > prints[i].querySelector('img').offsetWidth,
                      'The viewer should enlarge the selected photo.');
            }
            function press(label) {
                const button = viewer.querySelector('button[aria-label="' + label + '"]');
                check(button?.offsetWidth && !button.disabled, 'Missing viewer action ' + label);
                button.click();
            }
            await checkPhoto(index);
            press('Next photo');
            await checkPhoto(index + 1);
            press('Previous photo');
            await checkPhoto(index);
            press('Close');
            await waitFor(() => !viewer.open && document.activeElement === trigger,
                          'Closing the photo should return focus to the original print.');
            check(scrollX === x && scrollY === y, 'Browsing photos moved the letter.');
        }
        function checkSelfContained() {
            check(location.protocol === 'file:' &&
                  !performance.getEntriesByType('resource').some(entry => /^https?:/.test(entry.name)),
                  'The exported file must open without a network connection.');
            const credit = document.querySelector('.credit a');
            const links = document.querySelectorAll('[href]:not([href^="#"])');
            check(!document.querySelector('[src]:not([src^="data:"])') &&
                  links.length === (credit ? 1 : 0) && (!credit || links[0] === credit),
                  'Only the Inkrail credit may link outside the file. All media must be embedded.');
        }
        function checkCredit() {
            const link = document.querySelector('.credit a');
            check(link?.textContent === 'Made with Inkrail' && link.href === 'https://aaryanverma.github.io/inkrail/' &&
                  link.target === '_blank' && link.relList.contains('noopener') && link.relList.contains('noreferrer'),
                  'The credit should open the Inkrail homepage without sharing the letter URL.');
            link.scrollIntoView({block:'center'});
            const box = link.getBoundingClientRect();
            check(box.height >= 44 && document.elementFromPoint(box.left + box.width/2, box.top + box.height/2) === link,
                  'The homepage link must be tappable below the open letter.');
        }
        checkSelfContained();
        function checkUnfold() {
            const [left, right] = [...document.querySelectorAll('.seal-half')].map(node => getComputedStyle(node));
            check(left.animationName === 'break-left' && right.animationName === 'break-right' &&
                  left.clipPath.startsWith('polygon(') && right.clipPath.startsWith('polygon(') &&
                  left.clipPath !== right.clipPath && right.visibility === 'visible',
                  'The wax must split into two moving halves along a crack.');
            check(getComputedStyle(get('envelope')).animationName === 'leave-desk' &&
                  getComputedStyle(document.querySelector('.flap')).animationName === 'lift' &&
                  getComputedStyle(document.querySelector('.insert')).animationName === 'slide-out' &&
                  getComputedStyle(get('reading-view')).animationName === 'arrive' &&
                  getComputedStyle(document.querySelector('.sheet'), '::after').animationName === 'flatten',
                  'Every letter should use the classic unfold.');
        }
        async function checkOpening() {
            const root = document.documentElement;
            const effect = root.dataset.effect;
            const reduced = matchMedia('(prefers-reduced-motion: reduce)').matches;
            if (reduced) {
                check(root.dataset.phase === 'open', 'Reduced motion must reveal the letter immediately.');
            } else {
                check(root.dataset.phase === 'opening', 'Tapping the seal must start opening the letter.');
                checkUnfold();
                check(!get('letter-effect') && !get('photo-fan-stage'), 'Effects must wait until the letter has unfolded.');
                await waitFor(() => root.dataset.phase === 'open', 'The animation must finish opening the letter.');
            }
            check(document.activeElement === get('letter'), 'The open letter should receive reading focus.');
            const stage = get('photo-fan-stage');
            if (!reduced && get('photo-fan')) {
                const photos = [...get('letter-body').querySelectorAll('.polaroids figure')];
                check(stage && stage.getAttribute('aria-hidden') === 'true' && getComputedStyle(stage).pointerEvents === 'none',
                      'The fan must stay out of keyboard, screen reader and touch navigation.');
                check(photos.length >= 2 && stage.children.length === photos.length && !stage.querySelector('button') &&
                      photos.every((print, i) => print.querySelector('img').src === stage.children[i].querySelector('img').src &&
                          print.querySelector('figcaption')?.textContent === stage.children[i].querySelector('figcaption')?.textContent),
                      'The fan should show each photo and caption in sheet order.');
                const cards = [...stage.children];
                check(cards.every(card => card.getAnimations().length === 1), 'Every print should move with the fan.');
            } else {
                check(!stage, 'Reduced motion and ordinary photos should skip the fan.');
            }
            const canvas = get('letter-effect');
            if (reduced || effect === 'none') {
                check(!canvas, 'Reduced motion and plain letters should skip effects.');
            } else {
                check(canvas instanceof HTMLCanvasElement && canvas.offsetWidth && canvas.offsetHeight &&
                      canvas.getAttribute('aria-hidden') === 'true' && getComputedStyle(canvas).pointerEvents === 'none',
                      'The ' + effect + ' effect must be visible without intercepting input.');
                await waitFor(() => !get('letter-effect'), 'The ' + effect + ' effect must clear itself.');
            }
            await waitFor(() => !get('photo-fan-stage'), 'The fan must return the prints to the letter.');
            check([...get('letter-body').querySelectorAll('.polaroids')].every(node => getComputedStyle(node).opacity === '1'),
                  'Photos must remain visible on their original pages.');
            checkSelfContained();
            checkCredit();
        }
        """

    private static let checkStationery = """
        const root = document.documentElement;
        if (preview && get('open-envelope')) {
            const instructions = get('instructions');
            check(get('open-envelope').disabled && !get('letter-body') && instructions.offsetWidth &&
                  instructions.textContent.trim(), 'A locked preview must show instructions without revealing the letter.');
            return;
        }
        const cover = get('cover'), opener = get('open-letter');
        const halves = opener.querySelectorAll('.seal-half .wax-face');
        const printed = get('signature-seal').querySelector('.wax-face');
        const emblem = printed.querySelector('.emblem');
        check(halves.length === 2 && [...halves].every(node => node.isEqualNode(printed)),
              'Both halves of the opening seal need the printed mark.');
        check(!cover.open && opener.offsetWidth && !get('reading-view').offsetWidth &&
              !get('letter-effect') && !get('preview-effect').offsetWidth &&
              !document.getAnimations().length,
              'The envelope must stay sealed without any animation or visible writing before a tap.');
        const wax = opener.querySelector('.seal-mount').getBoundingClientRect();
        const hit = document.elementFromPoint(wax.left + wax.width / 2, wax.top + wax.height / 2);
        check(wax.width && wax.height && opener.contains(hit), 'A tap on the wax must reach the opener.');
        check(!document.querySelector('audio, #paper-sound') && opener.querySelector('.action-label').textContent === 'Open letter',
              'Only the seal should open the letter. There should be no player.');
        if (preview) {
            check(!root.hasAttribute('data-phase') && !get('sound-toggle').offsetWidth &&
                  opener.matches('details#cover > summary#open-letter'),
                  'Script-free previews must use a native disclosure control without a scripted sound toggle.');
            const reduced = matchMedia('(prefers-reduced-motion: reduce)').matches;
            hit.click();
            check(cover.open && get('reading-view').offsetWidth, 'A tap should open the letter without scripts.');
            check(!get('photo-fan-stage') && [...get('letter-body').querySelectorAll('.polaroids')]
                  .every(node => getComputedStyle(node).opacity === '1'), 'Script-free previews keep the prints on paper.');
            if (!reduced) checkUnfold();
            const previewEffect = get('preview-effect');
            check(Boolean(previewEffect.offsetWidth) === (!reduced && root.dataset.effect !== 'none'),
                  'The preview should respect the selected effect and reduced motion.');
            if (!reduced && root.dataset.effect !== 'none') {
                const artwork = {butterflies:['.butterfly',8], poppers:['.pop',2], snow:['.flurry i',70], fireworks:['.firework',5]};
                const [selector, count] = artwork[root.dataset.effect];
                const duration = parseFloat(getComputedStyle(root).getPropertyValue('--opening-duration'));
                const animations = previewEffect.getAnimations({subtree:true});
                check(previewEffect.querySelectorAll(selector).length === count && animations.length >= count &&
                      animations.every(a => a.effect.getTiming().delay >= duration - .01 &&
                          Number.isFinite(a.effect.getComputedTiming().endTime)),
                      'The ' + root.dataset.effect + ' effect should begin after the paper opens and then finish.');
                check([...previewEffect.querySelectorAll('use')].every(use => get(use.getAttribute('href').slice(1))),
                      'The effect should contain every piece of its artwork.');
            }
            document.getAnimations().forEach(a => a.finish());
            checkCredit();
        } else {
            // WebKit may omit script elements entirely in a script-free preview.
            const track = get('opening-sound');
            check(track?.matches('script[type="application/octet-stream"]') && track.textContent.length,
                  'The opening recording should be available to JavaScript.');
            check(!get('preview-effect').offsetWidth, 'Interactive letters must not display the preview animation.');
            check(root.dataset.phase === 'closed', 'An interactive letter must start with a sealed envelope.');
            const fallback = root.dataset.effect === 'none', blocked = root.dataset.effect === 'snow';
            const muted = root.dataset.effect === 'poppers';
            const play = HTMLMediaElement.prototype.play;
            let attempts = 0, audio, offset, playedBuffer, closed = false;
            HTMLMediaElement.prototype.play = function() {
                attempts++;
                audio = this;
                if (blocked || fallback) return Promise.reject(new Error('Simulated media policy'));
                check(!audio.muted, 'The recording should be audible by default.');
                audio.muted = true;
                return play.call(audio);
            };
            let finishResume;
            if (blocked) {
                window.AudioContext = function() { throw new Error('Simulated Web Audio policy'); };
            } else if (fallback) {
                // Hold the fallback until the letter is open, even on a fast decoder.
                const resumed = new Promise(resolve => { finishResume = resolve; });
                Object.defineProperty(document, 'hidden', {value:false});
                performance.now = () => 0;
                window.AudioContext = class extends OfflineAudioContext {
                    constructor() { super(1, 44100, 44100); }
                    async resume() {
                        await resumed;
                        performance.now = () => 580;
                    }
                    createBufferSource() {
                        return {connect() {}, start(time, seconds) {
                            playedBuffer = this.buffer;
                            offset = seconds;
                            this.onended();
                        }};
                    }
                    async close() { delete performance.now; closed = true; }
                };
            }
            if (muted) get('sound-toggle').click();
            hit.click();
            check(attempts === (muted ? 0 : 1), 'Only an unmuted tap should play the track.');
            if (!muted) check(!audio.isConnected && !audio.controls &&
                              audio.src === 'data:audio/mpeg;base64,' + track.textContent,
                              'The seal must play the embedded recording off the page.');
            await checkOpening();
            if (fallback) {
                finishResume();
                await waitFor(() => closed, 'The Web Audio fallback should finish and close its context.');
                // The reader catches playback errors, so assert on the captured source here.
                check(playedBuffer, 'The Web Audio fallback should start the decoded recording.');
                check(Math.abs(offset - .58) < .001, 'Delayed Web Audio should join the track at 0.58s, got ' + offset + 's.');
                const samples = playedBuffer.getChannelData(0), rate = playedBuffer.sampleRate;
                const peak = (a,b) => samples.subarray(a*rate,b*rate).reduce((m,x)=>Math.max(m,Math.abs(x)),0);
                check(peak(0,.10) > .1 && peak(.2,.45) < .005 && peak(.48,1.15) > .1,
                      'The sound needs a wax crack followed by the paper rustle.');
            } else if (!blocked && !muted) {
                await waitFor(() => audio.ended, 'The tap should play the entire embedded track.');
            }
        }
        check(!document.querySelector('audio, #paper-sound'), 'Even blocked audio must never reveal a separate player.');
        check((!cover.offsetHeight || getComputedStyle(cover).visibility === 'hidden') &&
              get('letter-body').offsetWidth && get('letter-body').textContent.includes('Zoë'),
              'The letter should be readable with no envelope covering it.');
        check(root.scrollWidth <= root.clientWidth, 'The letter must fit a phone without horizontal scrolling.');
        const sheets = [...get('letter-body').querySelectorAll('.sheet')];
        check(sheets.length === (location.pathname.endsWith('/pages-check.html') ? 5 : 1), 'Unexpected sheet count.');
        check(sheets.every(node => getComputedStyle(node).backgroundColor === 'rgb(229, 215, 183)'), 'Missing cream paper.');
        check(sheets.every(node => getComputedStyle(node, '::before').backgroundSize.startsWith('480px')), 'Missing cotton texture.');
        await checkBackground(getComputedStyle(sheets[0], '::before'), 'webp', 640, 640);
        check(sheets.every((node, index) => !index || node.offsetHeight &&
              node.getBoundingClientRect().top > sheets[index-1].getBoundingClientRect().bottom),
              'Each sheet needs its own visible space, even when blank.');
        check(sheets.at(-1).contains(get('signature-seal')), 'The signature belongs on the last sheet.');
        if (sheets.length > 1) {
            const prints = sheets.at(-1).querySelectorAll('.polaroids img');
            check(prints.length === 2 && (await document.fonts.load('17px Caveat')).length === 1,
                  'Expected two prints and the embedded caption font on the last sheet.');
            const sealTop = get('signature-seal').getBoundingClientRect().top;
            for (const print of prints) {
                await print.decode();
                const box = print.parentNode.getBoundingClientRect();
                check(print.naturalWidth && print.offsetWidth === print.offsetHeight && box.bottom < sealTop &&
                      box.left >= 0 && box.right <= root.clientWidth, 'The Polaroid must fit the sheet above the wax.');
            }
            if (preview) {
                check(!get('photo-viewer')?.open && !get('letter-body').querySelector('.polaroids button'),
                      'Script-free previews should show the original prints without viewer controls.');
            } else {
                await checkPhotoViewer(0);
            }
        }
        const writing = getComputedStyle(get('letter-body'));
        check(writing.color === 'rgb(33, 61, 87)' && writing.fontSize === '18px',
              'The ink and typeface must match the chosen stationery.');
        if (root.dataset.font === 'laBelleAurore') await checkHandwriting();
        else if (['typewriterLight', 'typewriterCondensed'].includes(root.dataset.font)) {
            const light = root.dataset.font === 'typewriterLight';
            check(writing.fontWeight === (light ? '300' : '400') && writing.fontStretch === (light ? '100%' : '75%'),
                  'Missing light weight or condensed width.');
            const fallback = await document.fonts.load('18px "Inkrail Roboto Serif"');
            check(writing.fontFamily.includes('Inkrail Local Typewriter') && writing.fontFamily.includes('Inkrail Roboto Serif') &&
                  fallback.length && fallback.every(face => face.status === 'loaded'), 'Missing offline typewriter fallback.');
        }
        else check(writing.fontFamily.includes('Georgia'), 'Missing Georgia.');
        const margins = [...document.querySelectorAll('.margin')];
        check(margins.length === 2 * sheets.length && margins.every(node => node.offsetWidth >= 14 && node.offsetHeight &&
              getComputedStyle(node).backgroundImage !== 'none' && (!preview || node.clientLeft > 0)),
              'Both botanical borders should be visible on every sheet.');
        const wide = parseFloat(getComputedStyle(sheets[0]).paddingLeft);
        root.dataset.wide = 'false';
        const narrow = parseFloat(getComputedStyle(sheets[0]).paddingLeft);
        check(wide > narrow && narrow > margins[0].offsetLeft + margins[0].offsetWidth,
              'Phone margins must respect the writing width and keep text clear of the ornaments.');
        root.dataset.wide = 'true';
        root.dataset.margin = 'none';
        check(margins.every(node => !node.clientLeft && getComputedStyle(node).backgroundImage === 'none'),
              'Plain paper should have no decorative rules.');
        root.dataset.margin = 'botanical';
        const sample = /emboss-([a-zA-Z]+)[.]html$/.exec(location.pathname);
        const style = sample ? sample[1] : 'makerMark';
        check(root.dataset.emboss === style, 'The paper mark changed on export.');
        for (const sheet of sheets) {
            const mark = sheet.querySelector('.emboss');
            if (style === 'none') {
                check(!mark.offsetWidth, 'Unmarked paper should be plain.');
                continue;
            }
            const bevel = getComputedStyle(mark);
            check(Math.abs(Number(bevel.opacity) - Math.pow(sample ? .35 : .7, .72)) < .00001,
                  'The relief must match the desk.');
            check(mark.offsetWidth && mark.offsetWidth === mark.offsetHeight &&
                  mark.getBoundingClientRect().bottom <= sheet.querySelector('.writing').getBoundingClientRect().top + 1,
                  'The impression must fit above the writing.');
            if (style === 'makerMark') {
                const mask = getComputedStyle(mark.firstElementChild).maskImage;
                check(mask.includes('data:image/png;base64,') &&
                      ['::before','::after'].every(edge => getComputedStyle(mark, edge).maskImage.includes(mask)),
                      'The maker’s mark and both rims must use the desk artwork.');
            } else {
                const image = new Image();
                image.src = bevel.backgroundImage.slice(4, -1).replace(/^["']|["']$/g, '');
                await image.decode();
                const canvas = document.createElement('canvas');
                canvas.width = canvas.height = 96;
                const ctx = canvas.getContext('2d');
                ctx.drawImage(image, 0, 0, 96, 96);
                // Sample the flower stem, the upright of the I, or the inner ring.
                const [x, y] = {botanical:[48,67], monogram:[35,48], sunburst:[48,33]}[style];
                const pixels = ctx.getImageData(x-1, y-1, 3, 3).data;
                check(pixels.some((value, i) => i % 4 === 3 && value > 100), 'Missing contour for ' + style);
            }
        }
        const faces = document.querySelectorAll('#signature-seal .wax-face');
        check(faces.length === 1 && faces[0].offsetWidth && root.dataset.waxColor === 'plum' &&
              root.dataset.waxShape === (emblem ? 'oval' : 'scalloped') &&
              getComputedStyle(faces[0]).backgroundSize === '100% 100%',
              'Expected one plum seal with the selected shape.');
        await checkBackground(getComputedStyle(faces[0]), 'png', 360, 288);
        const imprint = faces[0].querySelector('.imprint');
        check(get('seal-caption').offsetWidth <= 1, 'The accessible caption should stay hidden.');
        if (emblem) {
            const style = getComputedStyle(emblem);
            check(emblem.offsetWidth && style.backgroundImage.includes('data:image/png;base64,') &&
                  style.backgroundSize === 'contain' && !imprint && get('seal-caption').textContent.includes('Personal emblem'),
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
        await checkPhotoViewer(0);
        await checkHandwriting();
        check(get('sound-toggle').getAttribute('aria-pressed') === 'false', 'Muting the envelope must carry through the reveal.');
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
