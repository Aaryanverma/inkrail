<div align="center">
  <img src="Sources/Inkrail/Resources/AppIcon.png" width="88" alt="Inkrail icon" />
  <h1>Inkrail</h1>
  <p><em>Paper, ink, and a little room to write.</em></p>
  <p>A free, offline typewriter for Mac, Windows, and Linux. Write a multi-page letter, tuck in a few Polaroids, and seal it in wax. Your reader can unfold it in a browser. No account needed.</p>
  <p><a href="#install">Install Inkrail</a> · <a href="https://youtu.be/obR2kbwALHg">Watch the demo</a> · <a href="https://aaryanverma.github.io/inkrail/#gallery">View gallery</a> · <a href="https://github.com/Aaryanverma/inkrail/releases/tag/v0.2.0">What’s new in v0.2.0</a></p>
  <a href="screenshots/inkrail-fireplace-desk.png"><img src="screenshots/inkrail-fireplace-desk.png" width="49%" alt="The Fireplace desk with a welcome note on ivory paper beside a brick hearth" /></a>
  <a href="screenshots/inkrail-rainy-window-desk.png"><img src="screenshots/inkrail-rainy-window-desk.png" width="49%" alt="The Rainy window desk with the same note between a reading lamp and rain-streaked glass" /></a>
</div>

## Install

| Platform | Download Inkrail |
| --- | --- |
| macOS 13 or later | [Homebrew cask](#homebrew) · [Universal ZIP for Intel and Apple silicon](https://github.com/Aaryanverma/inkrail/releases/latest/download/Inkrail.zip) |
| Windows | [Microsoft Store](https://apps.microsoft.com/detail/9nq2fds73hpz) · [x64 ZIP](https://github.com/Aaryanverma/inkrail/releases/latest/download/Inkrail-Windows-x64.zip) · [ARM64 ZIP](https://github.com/Aaryanverma/inkrail/releases/latest/download/Inkrail-Windows-arm64.zip) |
| Ubuntu 24.04 or Debian 13 | [x64 .deb](https://github.com/Aaryanverma/inkrail/releases/latest/download/Inkrail-Linux-x64.deb) · [ARM64 .deb](https://github.com/Aaryanverma/inkrail/releases/latest/download/Inkrail-Linux-arm64.deb) |
| Fedora | [x64 .rpm](https://github.com/Aaryanverma/inkrail/releases/latest/download/Inkrail-Linux-x64.rpm) · [ARM64 .rpm](https://github.com/Aaryanverma/inkrail/releases/latest/download/Inkrail-Linux-arm64.rpm) |
| Linux portable archive | [x64 .tar.gz](https://github.com/Aaryanverma/inkrail/releases/latest/download/Inkrail-Linux-x64.tar.gz) · [ARM64 .tar.gz](https://github.com/Aaryanverma/inkrail/releases/latest/download/Inkrail-Linux-arm64.tar.gz) |

**Already installed?** Open **Make it yours → Updates** and choose **Check for Updates** or, in the Store edition, **Open Microsoft Store**. If you don’t see the Updates tab, visit the [latest release](https://github.com/Aaryanverma/inkrail/releases/latest).

### macOS

Unzip **Inkrail.zip** and drag **Inkrail.app** into Applications. Inkrail is unnotarized. If macOS blocks the first launch, go to **System Settings → Privacy & Security** and choose **Open Anyway** for Inkrail.

#### Homebrew

```sh
brew tap aaryanverma/inkrail https://github.com/Aaryanverma/inkrail.git
brew install --cask aaryanverma/inkrail/inkrail
```

<details>
  <summary>Update, uninstall, or resolve a Homebrew trust warning</summary>

- Update with `brew upgrade --cask aaryanverma/inkrail/inkrail`.
- Uninstall with `brew uninstall --cask aaryanverma/inkrail/inkrail`, then remove the tap with `brew untap aaryanverma/inkrail`.
- If Homebrew flags the tap as untrusted, review [Homebrew’s tap trust guidance](https://docs.brew.sh/Tap-Trust) before trusting it.

</details>

### Windows

Install from the Microsoft Store or use a portable ZIP. Choose **x64** for Intel or AMD, or **ARM64** for ARM PCs. Select **Extract All**, then open **Inkrail.exe** in the extracted folder. If prompted, install [Microsoft Edge WebView2](https://developer.microsoft.com/microsoft-edge/webview2/).

**Upgrading an older Store copy?** Update it in place and open it once before uninstalling to [recover your letters](docs/STORAGE.md#windows-store-upgrades).

### Linux

Run `uname -m` to choose **x64** for `x86_64` or **ARM64** for `aarch64`. In your download folder, use the command for your system. Replace `x64` with `arm64` on ARM.

- **Ubuntu or Debian** — `sudo apt install ./Inkrail-Linux-x64.deb`
- **Fedora** — `sudo dnf install ./Inkrail-Linux-x64.rpm`
- **Portable** — Extract the archive and run `./inkrail` from the extracted folder. To add Inkrail to your applications menu, run `./install.sh` as your regular user. [Dependencies and setup](packaging/linux/START-HERE.txt)

If you used a Linux preview, close it before opening the new version. [Moving your letters from a preview](docs/STORAGE.md#upgrade-from-a-linux-preview)

## At your desk

Start a letter with **⌘N** on Mac or **Ctrl+N** on Windows and Linux. Inkrail saves as you type. Choose **Add page** (**⌘Return** or **Ctrl+Enter**) to insert a page after the current one. Use the arrows beside the page number to turn pages.

Open **Make it yours** with `⌘,` on Mac or `Ctrl+,` on Windows and Linux.

- Under **Paper**, choose a sheet or a paper roll and set the margins. Under **Type**, pick your ribbon ink and try twelve typefaces, including four handwriting styles.
- **Desk** lets you write by the **Fireplace** or a **Rainy window**. Each starts its matching sound. Entering **Focus Mode** stops ambient playback and hides the scenery and decorative margins.
- **Sound** offers six ambient sounds that vary as you write. The music note opens the sound settings, the button beside it starts or stops playback, and the speaker mutes the typewriter separately.

[Keyboard shortcuts](https://aaryanverma.github.io/inkrail/#shortcuts) · [Desk and sound settings](https://aaryanverma.github.io/inkrail/#desk-sounds)

### Adding photos

[Open the sample letter “Sunday rain”](https://aaryanverma.github.io/inkrail/sunday-rain.html). Tap the wax seal to watch four Polaroids fan out, then tap a print to see it up close.

<a href="https://aaryanverma.github.io/inkrail/sunday-rain.html"><img src="docs/assets/inkrail-polaroids.webp" width="720" alt="Four captioned Polaroids on the desk on either side of an open letter to Mira" /></a>

Choose **Add Polaroid…** beside the seal at the foot of the paper, then **Choose photos…**. Select one or more JPEGs or PNGs (HEIC also works on Mac). Each file can be up to 10 MB and 50 megapixels. A letter can hold up to eight photos.

Select a thumbnail to preview the square crop and add an optional handwritten caption of up to 32 characters. The prints sit below the writing on the current page. You can also leave the page blank and send just the photos. Use **Edit Polaroids…** on that page to add more, change captions or remove a print.

Inkrail keeps a small copy in the letter. **Interactive Letter**, **Letter as PDF** and **Markdown** include photos and captions. Text, RTF and Text-Only PDF omit them.

### Sealing and exporting

Choose **Seal letter…** at the foot of the page. Type your initials or choose **Image → Choose image…** to turn a PNG or JPEG into a gold impression. Pick the shape and wax color, then choose **Apply seal**.

To send a letter, open the export menu and choose **Export Interactive Letter**. You can pick an effect under **After unfolding** and set a password with **Require a password**. Send the single HTML file as an attachment and share any password separately.

**Fan out photos on opening** is checked by default for letters with at least two Polaroids. Uncheck it to keep the photos on the paper for that export. When the letter unfolds, the photos fan out together, then settle on the desk beside the page they came from. On narrow screens, photo-only pages and printed copies, the photos stay on the paper. Tap again or scroll to skip the animation. Reduced motion and script-free previews show the final arrangement immediately.

In a browser with JavaScript enabled, tap any Polaroid to enlarge the photo and its caption. Use the arrows to browse photos from every page. Tap **×**, tap outside the print or press **Escape** to return to your place in the letter.

The letter opens offline. Tap the wax seal or **Open letter** to unfold it. With JavaScript enabled, the same tap plays the wax crack and paper rustle unless you mute the sound or the browser blocks playback.

On iPhone, WhatsApp and Files previews may limit sound and animation. In supported previews without JavaScript, unprotected letters open silently when tapped. For sound or to enter a password, open the saved file in a browser with JavaScript enabled.

Every export saves all pages in order in one file.

| What you want to do | Export format |
| --- | --- |
| Send a sealed envelope that opens in a browser | **Interactive Letter** |
| Print the letter with its paper, ink, photos, captions, and seal | **Letter as PDF** |
| Print the formatted words without stationery or a seal | **Text-Only PDF** |
| Edit the formatted text in a word processor | **Rich Text (RTF)** |
| Transfer a letter between computers with its page breaks, formatting, photos and seal | **Markdown** |
| Save a plain text copy | **Text** |

## Your letters

Open the **letter box** with **⇧⌘O** or **Ctrl+Shift+O** to search by title, text or photo caption. To recover a letter, choose **Recently deleted → Restore** within **30 days**.

Undo and Redo follow your edits across pages while the letter is open. To recover writing after reopening Inkrail, click the clock beside the letter in the letter box. Choose a draft under **Earlier versions** and select **Open Copy**. Your current draft stays intact.

Inkrail saves letters on your computer. Open **Make it yours → Storage** to find or move your library. Keep a separate backup. If a save fails, export a copy before closing. [Storage and recovery](docs/STORAGE.md)

---

## Inspiration

Some of the typewriter visuals of Inkrail were inspired by Rafikki Studio’s [Platen — Paper & Ink](https://apps.apple.com/in/app/platen-paper-ink/id6809529696) for iOS. When work on Inkrail began, Platen had no desktop version. Inkrail is an independent project and receives no sponsorship from Platen.

---

<div align="center">
  <p>Made with ❤︎ by <strong><a href='https://linkedin.com/in/aaryanverma' target='_blank'>Aaryan Verma</a></strong></p>

[Website](https://aaryanverma.github.io/inkrail/) · [FAQ](https://aaryanverma.github.io/inkrail/#questions) · [Privacy](https://aaryanverma.github.io/inkrail/privacy.html) · [Build from source](docs/DEVELOPMENT.md) · [MIT license](LICENSE)
</div>
