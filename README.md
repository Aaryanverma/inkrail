<div align="center">
  <img src="docs/assets/inkrail-app-icon.png" width="80" alt="" />
  <h1>Inkrail</h1>
  <p><em>Paper, ink, and a little room to write.</em></p>
  <p>A free, offline typewriter for Mac, Windows, and Linux.<br />
  Keep a journal, draft a story, write a poem, or send a letter.</p>
  <p>Inkrail saves your writing on your computer as you type. No account needed.</p>
  <p>
    <strong><a href="#install">Install</a></strong> ·
    <a href="#at-your-desk">Start writing</a> ·
    <a href="#your-library">Your library</a> ·
    <a href="https://aaryanverma.github.io/inkrail/#gallery">Gallery</a> ·
    <a href="https://youtu.be/obR2kbwALHg">Demo</a> ·
    <a href="#sharing-letters">Sharing letters</a>
  </p>
  <a href="docs/assets/inkrail-story.webp"><img src="docs/assets/inkrail-story.webp" width="49%" alt="The short story “Platform Six” on ivory paper beside a fireplace" /></a>
  <a href="docs/assets/inkrail-journal.webp"><img src="docs/assets/inkrail-journal.webp" width="49%" alt="A journal entry about tea on the roof, written in Caveat beside a rainy window" /></a>
</div>

## Install

| Platform | Download |
| --- | --- |
| iPadOS 17+ | [Build and install with Xcode](iPad/README.md) |
| macOS 13+ | [Universal ZIP][mac] · [Homebrew](#homebrew) |
| Windows | [Microsoft Store][store] · [x64&nbsp;ZIP][win-x64] · [ARM64&nbsp;ZIP][win-arm64] |
| Ubuntu 24.04 / Debian 13 | [x64&nbsp;.deb][deb-x64] · [ARM64&nbsp;.deb][deb-arm64] |
| Fedora | [x64&nbsp;.rpm][rpm-x64] · [ARM64&nbsp;.rpm][rpm-arm64] |
| Linux AppImage | [x64&nbsp;AppImage][appimage-x64] · [ARM64&nbsp;AppImage][appimage-arm64] |
| Portable Linux | [x64&nbsp;.tar.gz][tar-x64] · [ARM64&nbsp;.tar.gz][tar-arm64] |

<details>
<summary><a name="macos"></a><strong>macOS</strong> · First launch and <a name="homebrew"></a>Homebrew</summary>

The ZIP works on Intel and Apple silicon. Unzip it and drag **Inkrail.app** into Applications.

Inkrail is unnotarized. If macOS blocks the first launch, open **System Settings → Privacy & Security** and choose **Open Anyway** for Inkrail.

To install Inkrail with [Homebrew](https://brew.sh/), run both commands in Terminal.

```sh
brew tap aaryanverma/inkrail
brew install --cask aaryanverma/inkrail/inkrail
```

**Already installed with Homebrew?** If your original `brew tap` command included the Inkrail GitHub URL, [switch to the dedicated tap](https://github.com/Aaryanverma/homebrew-inkrail#switch-from-the-old-tap) to keep receiving updates.

- **Update** with `brew upgrade --cask aaryanverma/inkrail/inkrail`.
- **Uninstall** with `brew uninstall --cask aaryanverma/inkrail/inkrail`, then `brew untap aaryanverma/inkrail`.
- If Homebrew flags the tap as untrusted, review [Homebrew’s tap trust guidance](https://docs.brew.sh/Tap-Trust) before trusting it.

</details>

<details>
<summary><a name="windows"></a><strong>Windows</strong> · Portable ZIP and WebView2</summary>

For a portable installation, choose **x64** for Intel or AMD, or **ARM64** for ARM PCs. Select **Extract All**, then open **Inkrail.exe** in the extracted folder. Install [Microsoft Edge WebView2](https://developer.microsoft.com/microsoft-edge/webview2/) if prompted.

</details>

<details>
<summary><a name="linux"></a><strong>Linux</strong> · Packages, AppImage, archives and upgrades</summary>

Run `uname -m`. Choose **x64** for `x86_64` or **ARM64** for `aarch64`. From your download folder, run the matching command, replacing `x64` with `arm64` on ARM.

- **Ubuntu or Debian** — `sudo apt install ./Inkrail-Linux-x64.deb`
- **Fedora** — `sudo dnf install ./Inkrail-Linux-x64.rpm`
- **AppImage** — Run `chmod +x Inkrail-Linux-x64.AppImage` once, then launch with `./Inkrail-Linux-x64.AppImage`. If FUSE is unavailable, use `./Inkrail-Linux-x64.AppImage --appimage-extract-and-run`.
- **Portable archive** — Extract the archive and run `./inkrail` from the extracted folder. To add Inkrail to your applications menu, run `./install.sh` as your regular user.

Both the AppImage and the archive need glibc 2.39+, GTK 3, WebKitGTK 4.1 (2.40+) and GStreamer for audio. [Dependencies and setup](packaging/linux/START-HERE.txt)

Close any Linux preview before opening the new version. [Move your library from a preview](docs/STORAGE.md#upgrade-from-a-linux-preview)

</details>

**Updating?** In **Make it yours → Updates**, choose **Check for Updates** or, in the Store edition, **Open Microsoft Store**. If the tab is missing, visit the [latest release](https://github.com/Aaryanverma/inkrail/releases/latest).

To [keep your writing from an older Store version](docs/STORAGE.md#windows-store-upgrades), update in place and open Inkrail once **before uninstalling**.

If you share a library between computers, update each one to **v0.3.0 or later** before editing drafts with photos. Older versions can drop photos when saving.

## At your desk

Choose **New letter** (<kbd>⌘N</kbd> on Mac or <kbd>Ctrl+N</kbd> on Windows and Linux) for a blank page. To pick up a draft from another editor, [import a text or Markdown file](docs/WRITING.md#start-writing) with <kbd>⌘O</kbd> or <kbd>Ctrl+O</kbd>.

- <a name="adding-photos"></a>**Keep a journal.** Put the date on the first line to use it as the title. Choose **[Add Polaroid…](docs/WRITING.md#adding-photos)** to add up to eight photos per draft. Each print can have a handwritten caption.
- **Draft a story.** Choose **Add page** to start a new scene. The word count covers the whole draft. **Undo** and **Redo** follow your edits across pages while the draft stays open.
- **Outline an essay.** Use Markdown headings to organize your notes. Export [Rich Text (RTF)](docs/WRITING.md#export-formats) to keep editing in a word processor, or a text-only PDF to proofread on paper.

In **[Make it yours](docs/WRITING.md#make-it-yours)**, choose your paper, ribbon ink, and typeface. Write by the fire, listen to the rain, or switch to **Focus Mode** for a quiet desk.

[Writing guide](docs/WRITING.md) · [Keyboard shortcuts](https://aaryanverma.github.io/inkrail/#shortcuts) · [All export formats](docs/WRITING.md#export-formats)

<a name="your-letters"></a>

## Your library

Open the **Letter box** with <kbd>⇧⌘O</kbd> or <kbd>Ctrl+Shift+O</kbd> to search all your writing by title, text, or photo caption.

- **Revisit a draft.** Click the clock beside it to [preview an earlier version](docs/STORAGE.md#recover-earlier-writing), then choose **Open Copy**. Inkrail keeps the previous save and up to 20 older versions per draft.
- **Recover deleted work.** Choose **Recently deleted → Restore** within **30 days** to bring back the draft and its history.
- **Back up your writing.** Find or move your local library in **Make it yours → Storage**. Keep a [separate backup](docs/STORAGE.md) of the whole folder, including **Photos** and **History**. If a save fails, export a copy before closing.

If a draft syncs before its photos, you can keep writing. Once **Photos** finishes syncing, reopen Inkrail and check that every print is visible before exporting.

## Sharing letters

<a name="sealing-and-exporting"></a>When you’re writing to someone, choose **[Seal letter…](docs/WRITING.md#sealing-and-exporting)** to stamp your initials or an image in wax. Pick the shape and color, then choose **Apply seal**.

Your reader can tap the seal to unfold the letter in a browser, then tap a Polaroid to browse photos from every page. No app or account needed.

[Open the letter reader](https://aaryanverma.github.io/inkrail/reader/) · [Unfold “Sunday rain”](https://aaryanverma.github.io/inkrail/sunday-rain.html) · [Try a sample link](https://aaryanverma.github.io/inkrail/reader/#sample) · [Scan a sample QR card](docs/assets/sunday-rain-card.png)

<details>
<summary>Send a reader link, QR card, or HTML file</summary>

Choose **Export Interactive Letter**, then pick a format under **Export as**.

- **Reader link.** Choose **Copy reader link** and paste it into a message. If Inkrail warns about a long link, choose **Save .inkrail…** and send the file with the reader address Inkrail copies.
- **QR card.** Preview the card and save the PNG. If it says [Scan, then tap the seal](screenshots/inkrail-qr-card-preview.png), you can print it. If it [asks for the original PNG](screenshots/inkrail-qr-card-file-preview.png), send the **original as a file or document**. A printout of that card only opens the [letter reader](https://aaryanverma.github.io/inkrail/reader/).
- **HTML file.** Send the saved file as an attachment. It opens offline in a browser.

For a private letter, select **Require a password** before exporting and send the password separately. The seal stays visible on the QR card.

**Already have an HTML export?** Open it in the [letter reader](https://aaryanverma.github.io/inkrail/reader/) and choose **Share → Copy link** or **Share → QR card**. [More about sending and opening letters](docs/WRITING.md#send-an-interactive-letter)

</details>

---

<div align="center">
  <p>Made with ❤︎ by <strong><a href="https://linkedin.com/in/aaryanverma">Aaryan Verma</a></strong></p>
  <a href="https://aaryanverma.github.io/inkrail/">Website</a> ·
  <a href="https://aaryanverma.github.io/inkrail/#questions">FAQ</a> ·
  <a href="https://aaryanverma.github.io/inkrail/privacy.html">Privacy</a> ·
  <a href="https://github.com/Aaryanverma/inkrail/releases/tag/v0.3.0">What’s new in v0.3.0</a> ·
  <a href="docs/DEVELOPMENT.md">Build from source</a> ·
  <a href="LICENSE">MIT license</a>
</div>

[mac]: https://github.com/Aaryanverma/inkrail/releases/latest/download/Inkrail.zip
[store]: https://apps.microsoft.com/detail/9nq2fds73hpz
[win-x64]: https://github.com/Aaryanverma/inkrail/releases/latest/download/Inkrail-Windows-x64.zip
[win-arm64]: https://github.com/Aaryanverma/inkrail/releases/latest/download/Inkrail-Windows-arm64.zip
[deb-x64]: https://github.com/Aaryanverma/inkrail/releases/latest/download/Inkrail-Linux-x64.deb
[deb-arm64]: https://github.com/Aaryanverma/inkrail/releases/latest/download/Inkrail-Linux-arm64.deb
[rpm-x64]: https://github.com/Aaryanverma/inkrail/releases/latest/download/Inkrail-Linux-x64.rpm
[rpm-arm64]: https://github.com/Aaryanverma/inkrail/releases/latest/download/Inkrail-Linux-arm64.rpm
[appimage-x64]: https://github.com/Aaryanverma/inkrail/releases/latest/download/Inkrail-Linux-x64.AppImage
[appimage-arm64]: https://github.com/Aaryanverma/inkrail/releases/latest/download/Inkrail-Linux-arm64.AppImage
[tar-x64]: https://github.com/Aaryanverma/inkrail/releases/latest/download/Inkrail-Linux-x64.tar.gz
[tar-arm64]: https://github.com/Aaryanverma/inkrail/releases/latest/download/Inkrail-Linux-arm64.tar.gz
