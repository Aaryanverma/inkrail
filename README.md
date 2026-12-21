<div align="center">
  <img src="Sources/Inkrail/Resources/AppIcon.png" width="88" alt="Inkrail icon" />
  <h1>Inkrail</h1>
  <p><em>Paper, ink, and a little room to write.</em></p>
  <p>A free, offline typewriter for Mac, Windows, and Linux. Send a wax-sealed letter your reader can unfold in a browser. No account needed.</p>
  <p><a href="#install">Install Inkrail</a> · <a href="https://youtu.be/tyesSG0Abu8">Watch the demo</a> · <a href="https://aaryanverma.github.io/inkrail/#gallery">View gallery</a></p>
  <a href="https://youtu.be/tyesSG0Abu8">
    <img src="screenshots/inkrail-light-mode.png" alt="Watch the Inkrail demo on Mac" width="680" />
  </a>
</div>

## Install

| Platform | Download Inkrail |
| --- | --- |
| macOS 13 or later | [Homebrew cask](#homebrew) · [Universal ZIP for Intel and Apple silicon](https://github.com/Aaryanverma/inkrail/releases/latest/download/Inkrail.zip) |
| Windows | [Microsoft Store](https://apps.microsoft.com/detail/9nq2fds73hpz) · [x64 ZIP](https://github.com/Aaryanverma/inkrail/releases/latest/download/Inkrail-Windows-x64.zip) · [ARM64 ZIP](https://github.com/Aaryanverma/inkrail/releases/latest/download/Inkrail-Windows-arm64.zip) |
| Ubuntu 24.04 or Debian 13 | [x64 .deb](https://github.com/Aaryanverma/inkrail/releases/latest/download/Inkrail-Linux-x64.deb) · [ARM64 .deb](https://github.com/Aaryanverma/inkrail/releases/latest/download/Inkrail-Linux-arm64.deb) |
| Fedora | [x64 .rpm](https://github.com/Aaryanverma/inkrail/releases/latest/download/Inkrail-Linux-x64.rpm) · [ARM64 .rpm](https://github.com/Aaryanverma/inkrail/releases/latest/download/Inkrail-Linux-arm64.rpm) |
| Linux portable archive | [x64 .tar.gz](https://github.com/Aaryanverma/inkrail/releases/latest/download/Inkrail-Linux-x64.tar.gz) · [ARM64 .tar.gz](https://github.com/Aaryanverma/inkrail/releases/latest/download/Inkrail-Linux-arm64.tar.gz) |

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

Install from the Microsoft Store or use a portable ZIP. Choose **x64** for Intel or AMD, or **ARM64** for ARM PCs. Select **Extract All**, then open **Inkrail.exe**. If prompted, install [Microsoft Edge WebView2](https://developer.microsoft.com/microsoft-edge/webview2/).

**Upgrading an older Store copy?** Update it in place and open it once before uninstalling to [recover your letters](docs/STORAGE.md#windows-store-upgrades).

### Linux

Run `uname -m` to choose **x64** for `x86_64` or **ARM64** for `aarch64`. In your download folder, use the command for your system. Replace `x64` with `arm64` on ARM.

- **Ubuntu or Debian** — `sudo apt install ./Inkrail-Linux-x64.deb`
- **Fedora** — `sudo dnf install ./Inkrail-Linux-x64.rpm`
- **Portable** — Extract the archive and run `./inkrail` from the extracted folder. [Dependencies and setup](packaging/linux/START-HERE.txt)

## At your desk

Press **⌘N** on Mac or **Ctrl+N** on Windows and Linux to start a letter. Inkrail saves as you type. If a save fails, export a copy before closing.

Open **Make it yours** with `⌘,` or `Ctrl+,` to choose paper, ink, typeface, and sounds. **Focus Mode** clears the desk.

In **v0.2.0**, choose **Add page** to continue a letter. Under **Desk**, try **Fireplace** or **Rainy window**. The music note controls ambient sound and the speaker controls the typewriter.

[Keyboard shortcuts](https://aaryanverma.github.io/inkrail/#shortcuts) · [Check for updates](https://github.com/Aaryanverma/inkrail/releases/latest)

### Sealing and exporting

Choose **Seal letter…** at the foot of the page, add your initials, pick a wax color, and choose **Apply seal**. Use the export button to save the whole letter in one file.

- **Interactive Letter** creates an HTML envelope your reader can open offline in a browser. If you select **Require a password**, share the password separately.
- **Letter as PDF** keeps the stationery and seal for printing.
- **Markdown** preserves formatting and the seal for import into Inkrail. **Text** saves a plain copy.
- **Text-Only PDF** and **Rich Text (RTF)** in v0.2.0 keep the formatted text without the stationery. Choose RTF to edit it in a word processor.

## Your letters

Open the **letter box** with **⇧⌘O** or **Ctrl+Shift+O** to search by title or text. To recover a letter, choose **Recently deleted → Restore** within **30 days**.

Inkrail saves letters on your computer. Open **Make it yours → Storage** to find or move your library. Keep a separate backup. [Storage and recovery](docs/STORAGE.md)

---

## Inspiration

<p>Highly inspired by <a href="https://apps.apple.com/in/app/platen-paper-ink/id6809529696">Platen — Paper &amp; Ink</a> app by Rafikki Studio for iOS.<br />

> At the time of making of Inkrail, Platen app was not built/available for Desktop (Mac/Linux/Windows). Inkrail fills that gap with extra features - completely free. Not sponsored by Platen.
---

<div align="center">
  <p>Made with ❤︎ by <strong><a href='https://linkedin.com/in/aaryanverma' target='_blank'>Aaryan Verma</a></strong></p>

[Website](https://aaryanverma.github.io/inkrail/) · [FAQ](https://aaryanverma.github.io/inkrail/#questions) · [Privacy](https://aaryanverma.github.io/inkrail/privacy.html) · [Build help](docs/DEVELOPMENT.md)
</div>