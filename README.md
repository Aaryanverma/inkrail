<div align="center">
  <img src="Sources/Inkrail/Resources/AppIcon.png" width="88" alt="Inkrail icon" />
  <h1>Inkrail</h1>
  <p><em>Paper, ink, and a little room to write.</em></p>
  <p>An offline typewriter for letters worth keeping. Choose your paper and ink, press your initials into wax, and send a letter your reader can unfold.</p>
  <p><a href="#install">Install Inkrail</a> · <a href="https://aaryanverma.github.io/inkrail/">Project Homepage</a></p>
</div>

Watch the demo ↓
<p align="center">
  <a href="https://youtu.be/tyesSG0Abu8">
    <img src="screenshots/inkrail-light-mode.png" alt="Watch the Inkrail macOS demo" width="760">
  </a>
</p>

<details>
  <summary>📸 View Gallery</summary>

| Light mode | Night writing |
| --- | --- |
| ![A welcome note on ivory paper, with a leafy sprig to the left of the sheet](screenshots/inkrail-light-mode.png) | ![The same note on dark paper, lit just above the walnut carriage](screenshots/inkrail-night-mode.png) |

| Night desk | Focus Mode |
| --- | --- |
| ![Two bronze lamps flank the dark sheet on a walnut desk](screenshots/inkrail-night-desk.png) | ![A wider ivory sheet and walnut carriage with the desk objects and footer controls hidden](screenshots/inkrail-focus-mode.png) |

| Botanical margins | Paper embossings |
| --- | --- |
| ![Green sprigs and purple buds border both sides of the welcome note](screenshots/inkrail-paper-margin-options.png) | ![Botanical, Monogram, Sunburst and Maker’s mark at 45% relief in day and night light](screenshots/inkrail-paper-embossings.png) |

| Seal options | Sealed letter |
| --- | --- |
| ![The Seal letter dialog previews the initials AV in red wax over a sheet with botanical margins](screenshots/inkrail-seal-options.png) | ![A red AV seal sits below “Always yours.” on the finished letter](screenshots/inkrail-seal-preview.png) |

| Machine styles | Maker’s mark |
| --- | --- |
| ![Twelve carriage finishes with Walnut selected](screenshots/inkrail-machine-customizations.png) | ![An embossed IR mark in the upper corner of a letter framed by two desk lamps](screenshots/inkrail-makers-mark.png) |

| Desk settings | Lighting settings |
| --- | --- |
| ![The Walnut study preset with paired bronze lamps in the desk preview](screenshots/inkrail-desk-customizations.png) | ![Night writing preview with sliders for lamp intensity and warmth](screenshots/inkrail-light-customizations.png) |

| Sound settings | Storage options |
| --- | --- |
| ![Six typewriter sound presets with volume and preview controls](screenshots/inkrail-sound-customizations.png) | ![The letters folder with controls to change its location or show it in Finder](screenshots/inkrail-storage-options.png) |

</details>

## Install

Inkrail is free and works offline without an account. Choose a download for your system. [v0.1.3 release notes](https://github.com/Aaryanverma/inkrail/releases/tag/v0.1.3)

| Platform | Download Inkrail |
| --- | --- |
| macOS 13 or later | [Homebrew cask](#homebrew) · [Universal ZIP for Intel and Apple silicon](https://github.com/Aaryanverma/inkrail/releases/download/v0.1.3/Inkrail.zip) |
| Windows | [x64 ZIP](https://github.com/Aaryanverma/inkrail/releases/download/v0.1.3/Inkrail-Windows-x64.zip) · [ARM64 ZIP](https://github.com/Aaryanverma/inkrail/releases/download/v0.1.3/Inkrail-Windows-arm64.zip) |
| Ubuntu 24.04 or Debian 13 | [x64 .deb](https://github.com/Aaryanverma/inkrail/releases/download/v0.1.3/Inkrail-Linux-x64.deb) · [ARM64 .deb](https://github.com/Aaryanverma/inkrail/releases/download/v0.1.3/Inkrail-Linux-arm64.deb) |
| Fedora | [x64 .rpm](https://github.com/Aaryanverma/inkrail/releases/download/v0.1.3/Inkrail-Linux-x64.rpm) · [ARM64 .rpm](https://github.com/Aaryanverma/inkrail/releases/download/v0.1.3/Inkrail-Linux-arm64.rpm) |
| Linux portable archive | [x64 .tar.gz](https://github.com/Aaryanverma/inkrail/releases/download/v0.1.3/Inkrail-Linux-x64.tar.gz) · [ARM64 .tar.gz](https://github.com/Aaryanverma/inkrail/releases/download/v0.1.3/Inkrail-Linux-arm64.tar.gz) |

### macOS

Both installation options work on Intel and Apple silicon Macs running macOS 13 or later.

#### Homebrew

If you use [Homebrew](https://brew.sh/), run both commands in Terminal to add Inkrail’s tap and install the app.

```sh
brew tap aaryanverma/inkrail https://github.com/Aaryanverma/inkrail.git
brew install --cask aaryanverma/inkrail/inkrail
```

| Action | Terminal command |
| --- | --- |
| Update Inkrail | `brew upgrade --cask aaryanverma/inkrail/inkrail` |
| Uninstall Inkrail and keep your letters | `brew uninstall --cask aaryanverma/inkrail/inkrail` |
| Remove the tap after uninstalling | `brew untap aaryanverma/inkrail` |

<details>
  <summary>Homebrew 6 reports an untrusted tap</summary>

The commands above use Inkrail’s full cask name. If `brew list` or a general `brew upgrade` flags the tap as untrusted, review [Homebrew’s tap trust guidance](https://docs.brew.sh/Tap-Trust). Only run `brew trust aaryanverma/inkrail` if you trust all current and future Homebrew packages and commands in this repository.

</details>

#### Universal ZIP

[Download Inkrail.zip](https://github.com/Aaryanverma/inkrail/releases/download/v0.1.3/Inkrail.zip), unzip it and drag **Inkrail.app** into **Applications**.

#### First launch

macOS may block this unnotarized build the first time you open it.

- In Applications, Control-click (or right-click) **Inkrail.app**, choose
**Open**, then choose **Open** again in the confirmation dialog. You only need
to do this the first time.
- If macOS does not offer that option, try opening the
app once, then go to **System Settings → Privacy & Security** and choose
**Open Anyway** for Inkrail.

### Windows

Install Inkrail from the Microsoft Store or use a portable ZIP from the table above. To choose a ZIP, check **Settings → System → About → System type**. Choose x64 for Intel or AMD, or ARM64 for an ARM-based PC such as Snapdragon. [Microsoft Store](https://apps.microsoft.com/detail/9nq2fds73hpz)

Choose **Extract All** and open **Inkrail.exe** in the extracted folder. Keep the folder together if you move the app.
If Inkrail asks for the Microsoft Edge WebView2 Evergreen Runtime, install it and reopen the app. [Get WebView2 from Microsoft](https://developer.microsoft.com/microsoft-edge/webview2/)

### Linux

1. **Find your processor.** Run `uname -m` in a terminal. Choose `x64` if it prints `x86_64`, or `arm64` if it prints `aarch64`.
2. **Download your package.** Choose the `.deb` for Ubuntu 24.04 or Debian 13, the `.rpm` for Fedora, or the portable `.tar.gz` for your processor. [Download table](#install)
3. **Install and open Inkrail.** Open a terminal in the folder containing the package. Run the command for your desktop, then open **Inkrail** from the applications menu.

   | Desktop | x64 | ARM64 |
   | --- | --- | --- |
   | Ubuntu 24.04 or Debian 13 | `sudo apt install ./Inkrail-Linux-x64.deb` | `sudo apt install ./Inkrail-Linux-arm64.deb` |
   | Fedora | `sudo dnf install ./Inkrail-Linux-x64.rpm` | `sudo dnf install ./Inkrail-Linux-arm64.rpm` |

For a portable installation, download the matching `.tar.gz`, extract it, and run `./inkrail` from the extracted folder in a desktop session. To add Inkrail to your own applications menu, run `./install.sh` there. The archive includes the .NET runtime and needs glibc 2.39+, GTK 3, WebKitGTK 4.1 (2.40+), and GStreamer for sound. [Portable setup and Arch dependencies](packaging/linux/START-HERE.txt)

For a development build, download the matching `Inkrail-Linux-x64` or `Inkrail-Linux-arm64` artifact from a successful Actions run and unzip it. [Actions builds](https://github.com/Aaryanverma/inkrail/actions/workflows/macos.yml)

If you used a Linux preview, close it before opening this build. The first launch can copy the lowercase preview profile, including its saved letters. [Preview migration and launcher instructions](docs/STORAGE.md#upgrade-from-a-linux-preview)

<details id="build-from-source">
  <summary>Build from source</summary>

Start in the repository root on the platform you’re building for.

| Platform | Tools | Build |
| --- | --- | --- |
| macOS | macOS 13+ and Apple’s Swift 5.9+ developer tools | Double-click **Launch.command** to build and open the app, or run `bash scripts/build-app.sh` and open `dist/Inkrail.app`. [Mac setup](docs/DEVELOPMENT.md#start-on-your-mac) |
| Windows | .NET 10 SDK and Python 3.9+ | Publish the host for the target CPU, then package it with the editor and assets. [Windows ZIP commands](docs/DEVELOPMENT.md#build-the-windows-zips) |
| Linux | Ubuntu 24.04 on x64 or ARM64, or Docker or Podman with Linux containers | [Build on Ubuntu](#build-on-ubuntu) · [Container build](docs/DEVELOPMENT.md#build-on-linux) |

### Build on Ubuntu

1. **Install the build tools.** On Ubuntu 24.04, run both commands to install the .NET 10 SDK, GTK and WebKitGTK headers, and packaging tools.

   ```bash
   sudo apt-get update
   sudo apt-get install dotnet-sdk-10.0 build-essential pkg-config python3 libwebkit2gtk-4.1-dev rpm
   ```

2. **Check that the SDK is available.** The output should include a version starting with `10.0.`. If you see `dotnet: command not found`, check that the install command above finished successfully in this Linux environment.

   ```bash
   dotnet --list-sdks
   ```

3. **Build the packages.** Open a terminal in the Inkrail source folder (the folder containing this README) and run the script as your regular user.

   ```bash
   bash packaging/linux/build.sh
   ```

   The script writes a `.deb`, an `.rpm`, and a portable `.tar.gz` to `dist/` for the processor you built on. To try your build on Ubuntu, open a terminal in `dist/` and use the `.deb` install command for your processor above. [Linux installation](#linux) · [Linux build checks](docs/DEVELOPMENT.md#build-on-linux)

</details>

### Check for updates

Open **Make it yours → Updates** to see your installed version. Choose **Check for Updates** to compare it with the latest stable release on GitHub. If a newer version is available, **View Release on GitHub** opens the release notes and downloads in your browser.

On Mac, **Inkrail → Check for Updates…** starts the check directly. On Windows and Linux, **Alt+F → Updates…** opens the Updates tab. Microsoft Store installations offer **Open Microsoft Store** instead.

Inkrail checks only when you ask. Your letters and settings stay out of the request, and Inkrail never installs an update automatically.

## At your desk

Start a new letter with **⌘N** on Mac or **Ctrl+N** on Windows and Linux. Inkrail saves as you type. The footer shows the word count and save status. If a save fails, export a copy before closing.

Choose **Add page** in the footer to insert a blank page after the current one.
Use the arrows beside **Page 1 of 2** to turn pages. Each page can keep rolling
as you type. To take out a page, clear its text and choose **Remove blank page**.
All pages share one letter-box entry, word count and seal.

| Action | Mac | Windows and Linux |
| :--- | :--- | :--- |
| New letter | ⌘N | Ctrl+N |
| Add page | ⌘Return | Ctrl+Enter |
| Bold / Italic / Underline | ⌘B / ⌘I / ⌘U | Ctrl+B / Ctrl+I / Ctrl+U |
| Clear inline formatting | `⌘\` | `Ctrl+\` |
| Letter box | ⇧⌘O | Ctrl+Shift+O |
| Make it yours | ⌘, | Ctrl+, |
| Focus Mode | ⇧⌘F | Ctrl+Shift+F |
| Night writing | ⌥⌘L | Ctrl+Alt+L |
| Typewriter sounds on / off | ⇧⌘M | Ctrl+Shift+M |
| Play / stop ambient sound | ⇧⌘J | Ctrl+Shift+J |
| Import text or Markdown | ⌘O | Ctrl+O |
| Export text | ⇧⌘E | Ctrl+Shift+E |
| Save now | ⌘S | Ctrl+S |

Use the **B**, *I*, and underline buttons at the foot of the paper to format a
selection or the words you type next. Each letter remembers its emphasis and
uses the typeface you choose in **Make it yours**. Copying between letters
preserves inline formatting. Pasting rich text from another app can also
preserve bold, italic, underline and strikethrough.

Markdown shortcuts work as you type. Use `*italic*`, `**bold**`, or
`***bold italic***`. Underscores work in the same patterns. Use
`~~strikethrough~~` or wrap inline code in backticks. To keep a multiline
example literal, surround it with matching lines of three backticks or tildes.

Start a paragraph with one to six hashes and a space for a heading. In
`# Hi`, typing the `H` hides the heading marker. For a quote, use `>`
and a space. For a list, use `-`, `*`, `+`, or a number followed by
`.` or `)`, then a space. Quote and list markers stay visible.
Markdown export keeps all three kinds of paragraph marker.

### Make yourself at home

Open **Make it yours** to change the paper, typeface, ribbon, carriage, and sounds. The desk starts with an ivory paper roll and a Walnut carriage on a brass rail. Under **Paper → Embossing**, adjust how deeply the maker’s mark is pressed into the sheet. **Paper → Paper surface → Margin style** offers botanical sprigs, ledger rules, Art Deco diamonds, and constellations.

Click the **music note** at the foot of the paper or open **Make it yours → Sound** to choose **Rain**, **Ocean**, **Fire**, **Train**, **Rain on roof**, or **Quiet night**. Fire is a stereo recording of wood crackling in an indoor fireplace. All six sounds loop offline. Use the play or stop button beside the note while writing.

Ambient playback starts off every time. The volume defaults to **25%**. Inkrail remembers your sound and volume, and the speaker button controls the typewriter separately.

For handwriting, open **Make it yours → Type → Writing font**. Try **Caveat** for a quick note, **Kalam** for rounded print, **La Belle Aurore** for loopy cursive, or **Oooh Baby** for a fine pen stroke. All four work offline. Handwriting pauses the worn ribbon effect so the pen strokes stay connected. Switch back to a typed face to restore your ribbon settings.

**Focus Mode** hides desk decorations and decorative paper margins. Your chosen margin style still appears in exports and returns when you leave Focus Mode. Turn on **Desk → Hide typewriter in Focus Mode** to remove the rail and carriage and use that space for writing. **Wider paper in Focus Mode** controls the sheet width separately.

To start each letter at the upper margin, choose **Paper → Page layout → Start writing → Top**. The paper feeds upward once your writing reaches the lower part of the sheet. [Paper roll and starting position](docs/DEVELOPMENT.md#paper-roll)

### Sealing and exporting

After writing, choose **Seal letter…** at the foot of the page. Enter up to 24
characters under **Text**, or select **Image → Choose image…** to use a photo,
signature, or emblem. Pick a shape and wax color, check the preview, then choose
**Apply seal**. Use **Edit seal…** to replace the image, switch to text, or remove the seal.

Choose a PNG or JPEG up to 10 MB and 50 megapixels. A simple design on a
transparent background works best. Inkrail creates a small gold impression
on your device and saves it with the letter. The original file stays untouched.

Choose a format from the export button on the paper. You can also use the **File** menu on Mac or press **Alt+F** on Windows and Linux.

**Every format saves the entire letter in one file**, in page order, from
whichever page you have open. PDFs and RTF start each new page on a fresh
sheet. Long pages can continue onto additional sheets. Markdown uses dividers
and plain text uses form feeds. Inkrail restores these breaks on import.

- **Export Letter as PDF…** preserves the stationery, formatting, and any wax seal for printing.
- **Export Text-Only PDF…** puts the formatted letter body on plain white pages. It leaves out the stationery, ink effects, and seal.
- **Export Rich Text (RTF)…** saves the same formatted body as an editable `.rtf` file for a word processor.
- **Export Markdown…** keeps the formatting and seal so you can import the letter on another computer running Inkrail.
- **Export Text…** saves a plain-text copy.
- **Export Interactive Letter** creates a self-contained HTML envelope. Your reader can open the file offline in a browser, turn the sound on or off, tap the seal and scroll through the pages.

  Under **After unfolding**, choose **Butterflies**, **Party poppers**, **Christmas snow**, or **New Year fireworks** for this copy. Each effect plays once and clears in a few seconds. Leave **None** selected for the classic unfold alone. Readers who use reduced motion see the letter immediately without effects.

  Quick Look and phone previews that block JavaScript show the open letter with its stationery and seal. To protect the letter, select **Require a password** and share the passphrase separately. Protected letters stay sealed in previews. In a browser, the letter unfolds after the reader enters the password.

## Your letters

Open the letter box to search by private title or any words in a letter.
Search works in both the active letter box and **Recently deleted**. Each view
groups letters by the month you last edited them, newest first. Inkrail reopens
the letter you last selected.

To give a letter a private title, right-click it on Mac and choose **Rename…**.
On Windows and Linux, use its pencil icon, right-click the letter, or press **F2** while
the letter has keyboard focus. Clear the title to use the opening line again.
Plain text includes the seal inscription or “Sealed” for an image seal.
Importing a Markdown copy into Inkrail restores the inscription or emblem,
shape, and wax color. The suggested filename comes from the letter’s opening line.

Inkrail saves letters locally. You can open the current library from within the app.

| Platform | Default library folder | Open the folder |
| :--- | :--- | :--- |
| macOS | `~/Library/Application Support/Inkrail/` | **Writing → Show Local Files** |
| Windows | `%APPDATA%\Inkrail\Library` | **Make it yours → Storage → Show in File Explorer** |
| Linux | `$XDG_DATA_HOME/Inkrail/Library` (usually `~/.local/share/Inkrail/Library`) | **Make it yours → Storage → Show in file manager** |

- To **move your library**, open **Make it yours → Storage → Change Location…** and
  choose a new or empty folder. Inkrail copies the whole library there and keeps the old copy.
- To **restore a deleted letter**, open the letter box and choose
  **Recently deleted → Restore** within **30 days**. After that window,
  Inkrail removes the deleted letter when it next checks.

Keep a separate backup of your library. [Storage & recovery →](docs/STORAGE.md)

## Inspiration

<p>Highly inspired by <a href="https://apps.apple.com/in/app/platen-paper-ink/id6809529696">Platen — Paper &amp; Ink</a> app by Rafikki Studio for iOS.<br />

> At the time of making of Inkrail, Platen app was not built/available for Desktop (Mac/Linux/Windows). Inkrail fills that gap with extra features - completely free. Not sponsored by Platen.
---

<div align="center">
  <p>Made with ❤︎ by <strong><a href='https://linkedin.com/in/aaryanverma' target='_blank'>Aaryan Verma</a></strong></p>
</div>
