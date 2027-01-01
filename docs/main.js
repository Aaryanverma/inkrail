/* Inkrail site — all enhancement code is optional; the static page remains usable without JS. */
(() => {
  'use strict';

  const downloadFormat = new Intl.NumberFormat('en-US', { notation: 'compact', maximumFractionDigits: 1 });

  function showDownloadCount(platform, total) {
    const count = document.getElementById(`${platform}-download-count`);
    if (!count || !Number.isSafeInteger(total) || total < 0) return;
    count.textContent = downloadFormat.format(total);
    count.title = total.toLocaleString('en-US');
    count.hidden = false;
  }

  async function loadReleaseCounts() {
    const linuxPackage = /^Inkrail-Linux-(x64|arm64)\.(deb|rpm|AppImage|tar\.gz)$/i;
    let url = 'https://api.github.com/repos/Aaryanverma/inkrail/releases?per_page=100';
    let mac = 0;
    let linux = 0;
    while (url) {
      const response = await fetch(url);
      if (!response.ok) return;
      for (const release of await response.json()) {
        for (const asset of release.assets) {
          if (asset.name === 'Inkrail.zip') mac += asset.download_count;
          if (linuxPackage.test(asset.name)) linux += asset.download_count;
        }
      }
      url = response.headers.get('Link')?.match(/<([^>]+)>; rel="next"/)?.[1];
    }
    showDownloadCount('mac', mac);
    showDownloadCount('linux', linux);
  }

  async function loadWindowsCount() {
    // The published total includes Microsoft Store installs as well as both ZIPs.
    const response = await fetch('https://raw.githubusercontent.com/Aaryanverma/inkrail/windows-stats/windows.json');
    if (!response.ok) return;
    const { total } = await response.json();
    showDownloadCount('windows', total);
  }

  // Each badge remains a usable link if its statistics are unavailable.
  loadReleaseCounts().catch(() => {});
  loadWindowsCount().catch(() => {});

  const MEDIA = 'https://raw.githubusercontent.com/Aaryanverma/inkrail/main/screenshots/';
  const images = {
    poem: { src: './assets/inkrail-poem.webp', alt: 'The four-line poem “Low tide” in blue ink on ivory paper above a walnut carriage', heroCaption: '“Low tide” · A poem in midnight blue.', galleryCaption: '“Low tide” · A poem in midnight blue.' },
    story: { src: './assets/inkrail-story.webp', alt: 'The short story “Platform Six” on ivory paper beside a fireplace', heroCaption: '“Platform Six” · A story by the fire.', galleryCaption: '“Platform Six” · The opening of a short story.' },
    journal: { src: './assets/inkrail-journal.webp', alt: 'A journal entry about tea on the roof, written in Caveat beside a rainy window', heroCaption: 'A Sunday journal entry in Caveat.', galleryCaption: 'A journal entry in Caveat handwriting by the window.' },
    history: { src: MEDIA + 'inkrail-version-history.png', alt: 'A preview of an earlier draft of “Platform Six” with the Open Copy button', galleryCaption: 'Try an earlier opening without losing your latest edits.' },
    photoEditor: { src: MEDIA + 'inkrail-polaroid-options.png', alt: 'The Polaroids editor shows four thumbnails, a square preview and the caption “Sunday rain”', galleryCaption: 'Preview the crop and write a caption for each print.' },
    readerLink: { src: MEDIA + 'inkrail-reader-link-options.png', alt: 'Export interactive letter with Require a password checked and Reader link selected', galleryCaption: 'Copy the reader link and send the password separately.' },
    qrCard: { src: MEDIA + 'inkrail-qr-card-preview.png', alt: 'QR card preview with a green wax seal and the instruction “Scan, then tap the seal”', galleryCaption: 'When the whole letter fits in the code, you can print the card.' },
    qrFile: { src: MEDIA + 'inkrail-qr-card-file-preview.png', alt: 'QR card preview asking the sender to attach the original PNG because the letter is too large for the code', galleryCaption: 'For a larger letter, send the original PNG as a file.' },
    day: { src: './assets/inkrail-light-mode.webp', alt: 'A leafy sprig sits beside an ivory sheet with a two-line welcome note above the walnut carriage', galleryCaption: 'A sprig beside the page in daylight.' },
    leather: { src: './assets/inkrail-leather-desk.webp', alt: 'Two bronze lamps light the opening of a hotel mystery on a brown leather desk', galleryCaption: 'The first chapter, typed in the leather study.' },
    oak: { src: './assets/inkrail-warm-oak-desk.webp', alt: 'A note to June in a handwriting font between two linen lamps on an oak desk', galleryCaption: 'An invitation to tea on warm oak.' },
    polaroids: { src: './assets/inkrail-polaroids.webp', alt: 'Four captioned Polaroids of a rainy evening rest on the green desk, two on each side of a letter to Mira', galleryCaption: 'Polaroids settle beside the letter as it opens.' },
    viewer: { src: './assets/inkrail-photo-viewer.webp', alt: 'An enlarged photo of rain on a window with the handwritten caption “Sunday rain” and arrows to browse the other photos', galleryCaption: 'Tap a print to see the photo and its caption up close.' },
    night: { src: './assets/inkrail-night-mode.webp', alt: 'A pool of warm light illuminates the welcome note just above the carriage on a dark sheet', heroCaption: 'A pool of light around the words.', galleryCaption: 'Warm light follows the writing line.' },
    nightDesk: { src: MEDIA + 'inkrail-night-desk.png', alt: 'Two bronze lamps cast amber light on a walnut desk on either side of a dark sheet', galleryCaption: 'Paired bronze lamps on the walnut desk.' },
    focus: { src: './assets/inkrail-focus-mode.webp', alt: 'A wide ivory sheet fills the desk in Focus Mode, with a welcome note above the walnut carriage and the footer controls hidden', heroCaption: 'A wider sheet in Focus Mode.', galleryCaption: 'A wider page with the desk controls tucked away.' },
    embossings: { src: MEDIA + 'inkrail-paper-embossings.png', alt: 'Botanical, Monogram, Sunburst, and Maker’s mark impressions compared on light and dark paper at 45% relief', galleryCaption: 'Four embossings in day and night light.' },
    mark: { src: MEDIA + 'inkrail-makers-mark.png', alt: 'The initials IR are pressed into the upper right corner of a letter above a pale carriage', galleryCaption: 'The maker’s mark pressed into the paper.' },
    margins: { src: MEDIA + 'inkrail-paper-margin-options.png', alt: 'Green sprigs and purple buds line both edges of the ivory sheet around the welcome note', galleryCaption: 'Botanical margins frame the page.' },
    machine: { src: MEDIA + 'inkrail-machine-customizations.png', alt: 'Twelve typewriter carriages in the Machine tab, with Walnut selected', galleryCaption: 'Walnut is one of twelve carriage styles.' },
    desk: { src: MEDIA + 'inkrail-desk-customizations.png', alt: 'The Desk tab previews paired bronze lamps on a walnut desk beside the sheet', galleryCaption: 'A walnut writing desk with paired bronze lamps.' },
    sound: { src: MEDIA + 'inkrail-sound-customizations.png', alt: 'The Sound tab shows ambient playback controls, six typewriter sound profiles and separate volume sliders', galleryCaption: 'Set the volume of the room and the keys separately.' },
    light: { src: MEDIA + 'inkrail-light-customizations.png', alt: 'The Light tab shows a night writing preview above the lamp intensity and warmth sliders', galleryCaption: 'Adjust the intensity and warmth of the lamp.' },
    storage: { src: MEDIA + 'inkrail-storage-options.png', alt: 'The Storage tab shows the letters folder with Change Location and Show in Finder controls', galleryCaption: 'Choose where to keep your writing.' },
    seal: { src: MEDIA + 'inkrail-seal-options.png', alt: 'The Seal letter dialog previews red wax stamped AV over a sheet with botanical margins', galleryCaption: 'Choose the inscription, shape, and wax color.' },
    letter: { src: MEDIA + 'inkrail-seal-preview.png', alt: 'A red AV wax seal sits beneath the closing words “Always yours.” on a letter at the writing desk', galleryCaption: 'The finished letter with its wax seal.' }
  };

  const heroImage = document.getElementById('hero-image');
  const heroCaption = document.getElementById('hero-scene-caption');
  const heroCount = document.getElementById('hero-scene-count');
  const heroButtons = [...document.querySelectorAll('[data-hero-scene]')];
  const galleryImage = document.getElementById('gallery-image');
  const galleryCaption = document.getElementById('gallery-caption');
  const galleryCounter = document.getElementById('gallery-counter');
  const galleryButtons = [...document.querySelectorAll('[data-gallery]')];
  let galleryActive = galleryButtons.find(button => button.classList.contains('is-active'))?.dataset.gallery;
  let heroRequest = 0;
  let galleryRequest = 0;

  function switchImage(img, source, caption, requestId, currentRequest, onReady) {
    if (!img || !source) return;
    img.classList.add('is-changing');
    const preloaded = new Image();
    preloaded.onload = () => {
      if (requestId !== currentRequest()) return;
      img.src = source;
      img.classList.remove('is-changing');
      onReady();
    };
    preloaded.onerror = () => {
      if (requestId !== currentRequest()) return;
      img.classList.remove('is-changing');
      caption.textContent = 'Couldn’t load this image. Please try again.';
    };
    preloaded.src = source;
    if (preloaded.complete && preloaded.naturalWidth > 0) preloaded.onload();
  }

  const twoDigits = value => String(value).padStart(2, '0');
  heroButtons.forEach((button, index) => button.addEventListener('click', () => {
    const key = button.dataset.heroScene;
    if (!images[key]?.heroCaption) return;
    const request = ++heroRequest;
    switchImage(heroImage, images[key].src, heroCaption, request, () => heroRequest, () => {
      heroButtons.forEach(b => {
        const active = b === button;
        b.classList.toggle('is-active', active);
        b.setAttribute('aria-pressed', String(active));
      });
      heroImage.alt = images[key].alt;
      heroCaption.textContent = images[key].heroCaption;
      heroCount.textContent = twoDigits(index + 1) + ' / ' + twoDigits(heroButtons.length);
    });
  }));

  galleryButtons.forEach((button, index) => {
    button.addEventListener('click', () => {
      const key = button.dataset.gallery;
      if (!images[key]) return;
      const request = ++galleryRequest;
      switchImage(galleryImage, images[key].src, galleryCaption, request, () => galleryRequest, () => {
        galleryActive = key;
        galleryButtons.forEach(b => {
          const active = b === button;
          b.classList.toggle('is-active', active);
          b.setAttribute('aria-pressed', String(active));
        });
        galleryImage.alt = images[key].alt;
        galleryCaption.textContent = images[key].galleryCaption;
        galleryCounter.textContent = twoDigits(index + 1) + ' — ' + twoDigits(galleryButtons.length);
      });
    });
    button.addEventListener('keydown', event => {
      if (event.key !== 'ArrowDown' && event.key !== 'ArrowUp' && event.key !== 'ArrowRight' && event.key !== 'ArrowLeft') return;
      event.preventDefault();
      const next = (index + (event.key === 'ArrowDown' || event.key === 'ArrowRight' ? 1 : -1) + galleryButtons.length) % galleryButtons.length;
      galleryButtons[next].focus();
      galleryButtons[next].click();
    });
  });

  // Load video only when the visitor clicks Play; no third-party iframe on initial page load.
  const videoDialog = document.getElementById('video-dialog');
  const videoContainer = document.getElementById('video-container');
  document.querySelectorAll('[data-open-video]').forEach(button => button.addEventListener('click', () => {
    if (!videoDialog || !videoContainer || typeof videoDialog.showModal !== 'function') {
      window.open('https://youtu.be/obR2kbwALHg', '_blank', 'noopener,noreferrer');
      return;
    }
    videoContainer.replaceChildren();
    const player = document.createElement('iframe');
    player.src = 'https://www.youtube-nocookie.com/embed/obR2kbwALHg?autoplay=1&rel=0';
    player.title = 'Inkrail — Video demonstration';
    player.allow = 'accelerometer; autoplay; encrypted-media; gyroscope; picture-in-picture; web-share';
    player.referrerPolicy = 'strict-origin-when-cross-origin';
    player.allowFullscreen = true;
    videoContainer.appendChild(player);
    videoDialog.showModal();
  }));
  videoDialog?.addEventListener('close', () => videoContainer.replaceChildren());

  const imageDialog = document.getElementById('image-dialog');
  document.getElementById('gallery-enlarge')?.addEventListener('click', () => {
    const dialogImage = document.getElementById('dialog-image');
    const title = document.getElementById('image-dialog-title');
    if (!dialogImage || !imageDialog || !images[galleryActive]) return;
    dialogImage.src = images[galleryActive].src;
    dialogImage.alt = images[galleryActive].alt;
    title.textContent = 'INKRAIL / ' + (galleryButtons.find(b => b.dataset.gallery === galleryActive)?.querySelector('strong')?.textContent || 'GALLERY').toUpperCase();
    imageDialog.showModal();
  });

  // Without dialog support, the links open the matching README instructions.
  document.querySelectorAll('.install-dialog').forEach(dialog => {
    if (!dialog.showModal) return;
    const feedback = dialog.querySelector('.copy-feedback');
    dialog.querySelectorAll('details').forEach(help => {
      help.addEventListener('toggle', () => {
        if (help.open && dialog.open) help.scrollIntoView({ block: 'nearest' });
      });
    });
    dialog.addEventListener('close', () => {
      if (feedback) feedback.textContent = '';
      dialog.querySelectorAll('details[open]').forEach(help => { help.open = false; });
    });
    document.querySelectorAll(`[data-install="${dialog.id}"]`).forEach(link => {
      link.setAttribute('aria-haspopup', 'dialog');
      link.setAttribute('aria-controls', dialog.id);
      link.addEventListener('click', event => {
        if (event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
        event.preventDefault();
        dialog.showModal();
        dialog.scrollTop = 0;
      });
    });
  });

  document.querySelectorAll('.media-dialog').forEach(dialog => {
    dialog.querySelectorAll('[data-close-dialog]').forEach(button => button.addEventListener('click', () => dialog.close()));
    dialog.addEventListener('click', event => { if (event.target === dialog) dialog.close(); });
  });

  document.querySelectorAll('[data-copy-path], [data-copy-commands]').forEach(button => {
    const commands = button.hasAttribute('data-copy-commands');
    const source = button.closest(commands ? '.brew-commands' : '.file-path');
    if (!source) return;
    const text = [...source.querySelectorAll('code')].map(code => code.textContent).join('\n');
    const feedback = commands ? source.querySelector('.copy-feedback') : document.getElementById('copy-feedback');
    if (!text) return;
    button.hidden = false;
    button.addEventListener('click', async () => {
      let copied = false;
      try { await navigator.clipboard.writeText(text); copied = true; } catch (_) {
        const input = document.createElement('textarea');
        input.value = text;
        input.style.position = 'fixed'; input.style.opacity = '0';
        (button.closest('dialog') || document.body).appendChild(input);
        input.select();
        try { copied = document.execCommand('copy'); } catch (_) { /* no clipboard permission */ }
        input.remove();
        button.focus({ preventScroll: true });
      }
      if (!feedback) return;
      const label = commands ? 'Homebrew commands' : button.dataset.copyPath + ' path';
      feedback.textContent = copied ? label + ' copied.' : 'Select the text to copy it.';
    });
  });
})();
