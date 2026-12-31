<div align="center">
  <img src="docs/assets/inkrail-app-icon.png" width="80" alt="" />
  <h1>Inkrail</h1>
  <p><em>Paper, ink, and a little room to write.</em></p>
  <p>A free offline typewriter for Mac, Windows and Linux.<br />
  Write a letter near fireplace or rainy window, tuck in a few Polaroids, and seal it in wax.</p>
  <p>No account needed.</p>
  <p>
    <strong><a href="#install">Install</a></strong> ·
    <a href="#sharing-letters">Sharing letters</a> ·
    <a href="https://aaryanverma.github.io/inkrail/reader/">Letter reader</a> ·
    <a href="https://aaryanverma.github.io/inkrail/sunday-rain.html">Unfold a letter</a> ·
    <a href="https://youtu.be/obR2kbwALHg">Demo</a> ·
    <a href="https://aaryanverma.github.io/inkrail/#gallery">Gallery</a>
  </p>
  <a href="screenshots/inkrail-fireplace-desk.png"><img src="docs/assets/inkrail-fireplace-desk.webp" width="49%" alt="A letter on ivory paper beside a glowing fireplace" /></a>
  <a href="screenshots/inkrail-rainy-window-desk.png"><img src="docs/assets/inkrail-rainy-window-desk.webp" width="49%" alt="The same letter by a reading lamp and a rain-streaked window" /></a>
</div>

## Install

| Platform | Download |
| --- | --- |
| macOS 13+ | [Universal ZIP][mac] · [Homebrew](#homebrew) |
| Windows | [Microsoft Store][store] · [x64&nbsp;ZIP][win-x64] · [ARM64&nbsp;ZIP][win-arm64] |
| Ubuntu 24.04 / Debian 13 | [x64&nbsp;.deb][deb-x64] · [ARM64&nbsp;.deb][deb-arm64] |
| Fedora | [x64&nbsp;.rpm][rpm-x64] · [ARM64&nbsp;.rpm][rpm-arm64] |
| Linux AppImage | [Check release assets for x64 or ARM64](https://github.com/Aaryanverma/inkrail/releases/latest) |
| Portable Linux | [x64&nbsp;.tar.gz][tar-x64] · [ARM64&nbsp;.tar.gz][tar-arm64] |

<details>
<summary><a name="macos"></a><strong>macOS</strong> · First launch and <a name="homebrew"></a>Homebrew</summary>

The ZIP works on Intel and Apple silicon. Unzip it and drag **Inkrail.app** into Applications.

Inkrail is unnotarized. If macOS blocks the first launch, open **System Settings → Privacy & Security** and choose **Open Anyway** for Inkrail.

To install with **Homebrew**, run both commands in Terminal.

```sh
brew tap aaryanverma/inkrail https://github.com/Aaryanverma/inkrail.git
brew install --cask aaryanverma/inkrail/inkrail
```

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

Close any Linux preview before opening the new version. [Move your letters from a preview](docs/STORAGE.md#upgrade-from-a-linux-preview)

</details>

**Updating?** In **Make it yours → Updates**, choose **Check for Updates** or, in the Store edition, **Open Microsoft Store**. If the tab is missing, visit the [latest release](https://github.com/Aaryanverma/inkrail/releases/latest).

To [keep your letters from an older Store version](docs/STORAGE.md#windows-store-upgrades), update in place and open Inkrail once **before uninstalling**.

## At your desk

1. **[Start a letter](docs/WRITING.md#start-a-letter)** with <kbd>⌘N</kbd> on Mac or <kbd>Ctrl+N</kbd> on Windows and Linux. Inkrail saves as you type. Choose **Add page** to keep writing.
2. **[Set the scene](docs/WRITING.md#make-it-yours)** in **Make it yours**. Pick your paper, ink, and typeface. Write by the fire, listen to the rain, or switch to **Focus Mode**.
3. <a name="adding-photos"></a>**[Tuck in photos](docs/WRITING.md#adding-photos)** with **Add Polaroid…** at the foot of the page. Each letter holds up to eight prints with handwritten captions.
4. <a name="sealing-and-exporting"></a>**[Seal your letter](docs/WRITING.md#sealing-and-exporting).** Choose **Seal letter…** and add your initials or an image. Pick the shape and wax color, then choose **Apply seal**.

[Writing guide](docs/WRITING.md) · [Keyboard shortcuts](https://aaryanverma.github.io/inkrail/#shortcuts) · [PDF, Markdown, RTF, and text exports](docs/WRITING.md#export-formats)

## Sharing letters

Your reader can tap the wax seal to unfold your letter in a browser. No app or account needed. Try it with the [sample reader link](https://aaryanverma.github.io/inkrail/reader/#sample) or [scan the sample QR card](docs/assets/sunday-rain-card.png).

Choose **Export Interactive Letter**, then pick a format under **Export as**.

- **Reader link.** Choose **Copy reader link** and paste it into a message. If Inkrail warns about a long link, choose **Save .inkrail…** and send the file with the reader address Inkrail copies.
- **QR card.** Preview the card and save the PNG. Short letters open with a scan. For larger letters, send the **original PNG as a file or document**. Your recipient can open it directly in the [letter reader](https://aaryanverma.github.io/inkrail/reader/).
- **HTML file.** Send the saved file as an attachment. It opens offline in a browser.

For a private letter, select **Require a password** before exporting and send the password separately. The seal stays visible on the QR card.

**Already have an HTML export?** Open it in the [letter reader](https://aaryanverma.github.io/inkrail/reader/) and choose **Share → Copy link** or **Share → QR card**. [More about sending and opening letters](docs/WRITING.md#send-an-interactive-letter)

## Your letters

Open the **letter box** with <kbd>⇧⌘O</kbd> or <kbd>Ctrl+Shift+O</kbd> to search by title, text, or photo caption.

- **Earlier drafts.** Click the clock beside a letter, pick a draft under **Earlier versions**, then choose **Open Copy**. Your current draft stays intact.
- **Deleted letters.** Choose **Recently deleted → Restore** within **30 days**.
- **Backups.** Find or move your local library in **Make it yours → Storage**. Keep a [separate backup](docs/STORAGE.md) of the whole folder, including **Photos**. If a save fails, export a copy before closing.

---

<i><small><a name="inspiration"></a>Rafikki Studio’s [Platen — Paper & Ink](https://apps.apple.com/in/app/platen-paper-ink/id6809529696) for iOS inspired parts of Inkrail’s typewriter design. Platen had no desktop version when work on Inkrail began. Inkrail is independent and receives no sponsorship from anyone.</small></i>

---

<div align="center">
  <p>Made with ❤︎ by <strong><a href="https://linkedin.com/in/aaryanverma">Aaryan Verma</a></strong></p>
  <a href="https://aaryanverma.github.io/inkrail/">Website</a> ·
  <a href="https://aaryanverma.github.io/inkrail/#questions">FAQ</a> ·
  <a href="https://aaryanverma.github.io/inkrail/privacy.html">Privacy</a> ·
  <a href="https://github.com/Aaryanverma/inkrail/releases/tag/v0.2.0">What’s new in v0.2.0</a> ·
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
[tar-x64]: https://github.com/Aaryanverma/inkrail/releases/latest/download/Inkrail-Linux-x64.tar.gz
[tar-arm64]: https://github.com/Aaryanverma/inkrail/releases/latest/download/Inkrail-Linux-arm64.tar.gz
