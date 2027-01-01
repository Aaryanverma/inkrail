# Inkrail development notes

[Back to the user guide](../README.md)

The Mac app uses Swift. The Windows x64 and ARM64 builds share the same .NET host, WebView2 editor and fonts. Linux uses GTK 3 and WebKitGTK with the same desk and .NET storage code as Windows. All builds package the artwork and typewriter recordings in `Sources/Inkrail/Resources`.

## Start on your Mac

The build script produces one ad-hoc signed, unnotarized `Inkrail.app` with Intel (`x86_64`) and Apple silicon (`arm64`) slices. macOS runs the native slice automatically.

To build from source, you need **macOS 13 or later** and **Apple's Swift 5.9+ developer toolchain**
(Xcode 15+ or a sufficiently recent Command Line Tools installation).
No Python, Node, package service, account, API key, or paid developer account
is required to build and run locally.

1. Open the source folder containing `Package.swift`.
2. Double-click **Launch.command**. It builds a native `.app` and opens it.
3. The resulting **dist/Inkrail.app** can be dragged into Applications.

Terminal alternative, from the extracted folder:

```bash
bash scripts/build-app.sh
open dist/Inkrail.app
```

If Apple's developer tools are not installed:

```bash
xcode-select --install
```

Complete the installer, then rerun the build command. If the installed tools
are too old for Swift 5.9, update them or install a current compatible Xcode.
If Xcode asks for first-launch setup or a license acceptance, finish that
inside Xcode before building again.

For development, open the folder's **Package.swift** in Xcode, select the
**Inkrail** scheme and **My Mac**, then press Run. This is a Swift package,
not a generated `.xcodeproj`; Xcode supports opening the package directly.
`swift run Inkrail` is another development option, but the built `.app` is
preferred for normal Dock and application-menu behavior.

## Build the Windows ZIPs

Install the .NET 10 SDK and Python 3.9 or later. From the repository root, run these commands in PowerShell. Each host uses its own publish directory so files from the two architectures stay separate.

```powershell
foreach ($arch in 'x64', 'arm64') {
    dotnet publish packaging/windows/host/Inkrail.csproj -c Release -r "win-$arch" --self-contained true -o ".build/host-$arch"
    if ($LASTEXITCODE -ne 0) { throw "Host build failed for $arch" }
    python packaging/windows/build-zip.py --arch $arch --host-dir ".build/host-$arch" --output "dist/Inkrail-Windows-$arch.zip"
    if ($LASTEXITCODE -ne 0) { throw "ZIP build failed for $arch" }
}
```

Both ZIPs contain `Inkrail.exe`, its .NET runtime and WebView2 loader, the complete editor and assets, license notices, `START-HERE.txt`, a SHA-256 file manifest and `Check-Inkrail.ps1`. Extract a ZIP on a matching PC with the Microsoft Edge WebView2 Evergreen Runtime installed. Run `.\Check-Inkrail.ps1` from the extracted folder to exercise the app with disposable new and legacy libraries.

## Run the tests

To check the photo importer, Markdown converter and interactive letter exporter shared by
Windows and Linux, run `node --test packaging/windows/tests/*.mjs` from the
repository root. The build and release workflow runs these tests with Node.js 24.

From the repository root on macOS with Xcode selected, run `swift test` for the
core models, preferences and storage. If a Command Line Tools installation
reports a missing `XCTest` module, use the full Xcode toolchain for this suite.
The standalone `bash scripts/check-storage-model.sh` checks autosave, recovery
and native editing with the Command Line Tools. Run `bash scripts/check-letter-pdf.sh` to check
line wrapping, pagination and seal placement in the native PDF renderer,
verify text-only PDFs omit artwork and check RTF formatting after reopening.
Run `bash scripts/check-writing-desk.sh --polaroids-only` to render the photo
picker, caption editor and a sample page with and without a seal in
`.build/writing-desk-check/`. The fixture uses bundled desk artwork.
Run `bash scripts/check-writing-desk.sh --seal-sheets-only` to check that
the seal editor and interactive export dialog keep their size and paper
margins when switching between text and image seals. It also checks that
HTML is the default and Return runs the selected export action exactly once.
Run `bash scripts/check-paper-feed.sh` to check scrolling, carriage clearance
and Undo after adding photos or pasting across pages.
Run `bash scripts/check-interactive-letter.sh` to generate sample HTML letters
in `.build/interactive-letter-check/` and check the seal, stationery, text
escaping and private-title handling in the Mac exporter. Add `--reader` to
check desktop photo placement, resize the open letter to phone width and
test the phone reader with and without page scripts in WebKit.
Check that an unprotected letter stays sealed until a tap on
the wax seal or **Open letter**. With JavaScript enabled, that tap plays both
sounds unless muted or blocked. Script-free previews open silently. Neither
mode shows a separate audio player. Open `Sunday rain.html` in the output
folder for a four-photo example of **Fan out photos on opening**.
The [GitHub Pages demo](sunday-rain.html) is a standalone copy of this
export using bundled desk artwork. To refresh it after checking the reader,
run this command from the repository root. It trims trailing whitespace
from the embedded font license.

```sh
sed 's/[[:blank:]]*$//' ".build/interactive-letter-check/Sunday rain.html" > docs/sunday-rain.html
```

The public demo PNG opens the same hosted sample as its QR code. If you
replace `docs/assets/sunday-rain-card.png`, update its byte count and SHA-256
in `isSampleCard` in `docs/reader/reader.js`. Run the reader tests to check
both the downloaded card and a changed copy. Personal cards still embed
their own letter data.

The Node.js tests and the Mac export check both read
`scripts/fixtures/interactive-letter.json`. Add shared cases there for the
expected HTML of each sheet and seal, or for changes to the bundled template
that both exporters must reject. The Windows packaged editor check also
exercises the template with the packaged assets.

Letters store up to eight photos in the optional `polaroids` array. Each
entry on disk has a zero-based `sheet` index, a lowercase hex `sha256` and
a single-line `caption` of up to 32 characters. The hash covers the rendered
JPEG bytes in `Photos/<sha256>.jpg`. Both hosts still read legacy base64
`jpeg` entries. They install new JPEGs before committing a letter and check
for unreferenced files during Recently Deleted maintenance. Backups, history,
trash and recovery copies all count as references.

Both hosts keep valid references to unavailable JPEGs through autosaves
and sheet edits. Only loaded photos reach the renderer. The Windows and
Linux bridge sends `unavailablePhotoSheets` to track their positions during
editing. The host keeps the hashes and captions and writes the usual
`polaroids` entries on disk.

After a complete scan, `.inkrail-unused-photos-v1.json` in the library root
maps unused JPEG hashes to the Unix second when they were first seen unused.
A subsequent complete scan may remove a verified JPEG after 30 days.
A reference or an absent JPEG clears its entry. File modification dates
can predate sync and do not determine expiration.

Both desks create a centered square crop
of at most 640 pixels per side and 256 KiB. Photos follow the writing on
their sheet, so text offsets and formatting ranges stay unchanged.
The Mac photo picker uses ImageIO. Windows and Linux load the local
`ui/vendor/libheif` WebAssembly decoder only for HEIC and HEIF photos.
The worker reads the primary still, applies its orientation and prepares
the square for the same JPEG encoder used for other photos. Hosts without
module workers run the same decoder on the editor thread. The decoder
and its notices ship with the desk and stay out of exported letters.
See `packaging/windows/ui/vendor/libheif/NOTICE.txt` for the pinned
package, source links and checksum. Both packaged editor checks use
`packaging/windows/tests/fixtures/oriented.heic`, a synthetic 96×64
four-color image that rotates clockwise on display.

Markdown carries each print in an embedded `data-inkrail-polaroid` image
at the end of the sheet, before any seal or page break.

Each interactive letter reuses one 360×288 PNG for the selected wax shape
and color. It embeds the full 640×640 paper grain as lossless WebP and the
required font faces as WOFF2. Text seals include Cinzel Decorative Bold.
Image seals omit that face. The desk uses the full wax sheet and PNG grain.

To redraw the wax sheet, run `python3 scripts/generate-letter-seal.py`
with NumPy and Pillow. After changing the sheet, grain or TrueType files,
run `bash scripts/generate-letter-assets.sh` with ImageMagick 7, `cwebp`
and fontTools with Brotli support. Then run `node scripts/sync-letter-reader.mjs`.
Builds use the checked-in files in `Sources/Inkrail/Resources` and `docs/reader`.

Both exporters embed `LetterEffect-photoViewer.html` once for a letter with
photos. Its dialog reuses the JPEG and caption from the selected print.
Without JavaScript, the prints remain visible without viewer controls.

Both desks enable `LetterEffect-photoFan.html` by default for letters with
at least two photos. Senders can turn it off for one export.
The `inkrail:unfolded` event starts one animation across all sheets.
It reuses the embedded images. At screen widths of 1140px and up, a grid
places the original prints beside each sheet with writing. They remain on
the paper for narrower windows, photo-only sheets and printing.

Both modes share the CSS animations for the wax breaking and paper unfolding.
For any of the four optional effects, the exporter embeds only the selected
`LetterEffect-*.html` fragment. Its CSS and SVG reproduce the desktop artwork
in script-free previews. One embedded `letter-opening.mp3` combines the wax
crack with `paper-unfold.mp3`. Run `python3 scripts/generate-letter-opening.py`
to regenerate this track. FFmpeg is needed only for regeneration.

Password-protected exports encrypt the entire rendered UTF-8 HTML document
using AES-256-GCM with a fresh 12-byte IV and a 16-byte authentication tag.
Both exporters derive the key from the exact UTF-8 passphrase using
PBKDF2-HMAC-SHA256 with 600,000 iterations and a fresh 16-byte salt. The outer
HTML holds the version, salt, IV and ciphertext with the tag appended. The
saved file shows a generic sealed envelope. Activating it prompts for
the passphrase. Successful decryption starts the opening animation.
On Windows, run `dotnet run --project packaging/windows/tests/StorageChecks.csproj --configuration Release`
to check the library and upgrade paths.

## Letter reader on GitHub Pages

GitHub Pages serves [the reader](reader/) directly from `docs/reader/`.
The desktop apps create links offline. There is no upload endpoint or storage
service. Keep the Pages path stable so previously sent links keep working.

After changing the shared renderer in `packaging/windows/ui/`, app templates,
font licenses or stock assets, refresh and check the published copies with Node 24.

```sh
node scripts/sync-letter-reader.mjs
node scripts/sync-letter-reader.mjs --check
node --test packaging/windows/tests/*.mjs
python3 -m http.server 8765 --bind 127.0.0.1 --directory docs
```

Open [the local reader](http://127.0.0.1:8765/reader/) and try the sample.
For Mac test letters, run `bash scripts/check-interactive-letter.sh`. From
`.build/interactive-letter-check/`, open the HTML and `reader-photos.inkrail`
files in the reader. To test the links in `reader-link.txt` and `reader-locked.txt`
locally, keep the part from `#` onward and substitute the local reader address.
The test password is `little blue cup at dawn`. Check retry, reload, mute,
photo order and whether the **Share** dialog preserves password protection.
Open `reader-link.png`, `reader-locked.png` and `reader-photos.png` in the
local reader too. The Mac app targets the public reader, so for a phone test
before publishing, use **Share → QR card** on the locally served reader.
Use HTTPS for password tests away from localhost.

The v1 link format uses unpadded base64url in the URL fragment.

| Prefix | Encoded bytes |
| --- | --- |
| `#v1.` | gzip of UTF-8 JSON |
| `#p1.` | 16-byte salt, 12-byte IV, then AES-GCM ciphertext and 16-byte tag over the gzip bytes, using the same key derivation as HTML |

The JSON contains stationery settings, formatted sheets, personal images,
effect, photo fan choice and an optional Mac font preference. The reader
parses the restricted body markup and rebuilds the document with the site's
own scripts and styles inside a sandboxed frame. Protected HTML uses the
same validation after local decryption. The reader adapts the two marked
standalone blocks in the trusted password template so only the rebuilt
letter reaches the frame.

At more than 2,000 characters the apps warn that messages may truncate a
link. Above 1,900,000 characters only file options are offered. The actual
limit depends on the recipient’s mail or chat app. An `.inkrail` file contains
`inkrail:` followed by the complete fragment without `#`. The reader accepts
files up to 32 MiB and limits uncompressed link data to 16 MiB. The standalone
HTML export remains available independently of these sharing limits.

### QR cards

The visible code holds the entire reader URL through 2,000 ASCII characters.
For longer letters the QR points to the same reader with `#card`. Every PNG
also carries the complete `.inkrail` bytes in one PNG `tEXt` chunk with keyword
`Inkrail`. A protected letter uses the same encrypted packet in both places.
The reader checks the length and CRC of the entry before processing it as a
letter. It skips the pixels entirely. Sending an image through a service that
re-encodes it may remove this chunk. Always test the original download.

macOS uses Core Image. The shared editor and Pages use the MIT-licensed
`uqr@0.1.2` package, with `dist/index.mjs` copied to `vendor/uqr/uqr.js`
and its license alongside. Both draw whole modules with medium error
correction and at least four clear modules on every side.

The two 1024 × 1536 backgrounds include only the stationery and type.
To change them, edit `scripts/fixtures/reader-stationery.png` or the typesetting
in `scripts/generate-reader-cards.swift`. Run `swift scripts/generate-reader-cards.swift`
on macOS with Baskerville and American Typewriter installed, then run the reader
sync script. The apps use the finished PNGs on every platform.

At export the selected wax and inscription or emblem go on the flap. This
impression is visible even on password-protected cards. The 2048 × 3072 output
places the seal at (1024, 1104) and the code at (1024, 2144) measured from
the upper left. Keep the coordinates in `LetterQRCard.swift` and `qr-card.js`
in sync. Check both designs and a near-limit link with a phone scanner.

## Build on Linux

On an x86-64 or ARM64 machine running Ubuntu 24.04, install the .NET 10 SDK and the native build tools, then run the build from the repository root.

```bash
sudo apt-get update
sudo apt-get install dotnet-sdk-10.0 build-essential pkg-config python3 libwebkit2gtk-4.1-dev rpm ca-certificates curl squashfs-tools
bash packaging/linux/build.sh
```

To build with Docker or Podman, run from the same checkout on a host with
Linux containers enabled. The argument selects the package architecture.
Cross-architecture builds need an engine configured to run that architecture
through emulation. Docker also needs the Buildx plugin for these builds.

```bash
bash packaging/linux/build-container.sh x64
bash packaging/linux/build-container.sh arm64
```

Use `all` to build both. The SDK publishes on the builder's native CPU and
the target container compiles the GTK library. Append `--smoke` to launch
the resulting app on Debian and Fedora before placing the packages in
`dist/`. CI runs these GUI checks on a runner matching each package's CPU.
Set `CONTAINER_ENGINE=docker` or `CONTAINER_ENGINE=podman` to select an engine.

The build writes an AppImage, portable archive, Debian package and RPM for each selected CPU to `dist/`. Set `INKRAIL_VERSION` to stamp a release version, such as `0.2.0`. Local builds default to the version in `packaging/Info.plist`.

`build-appimage.sh` wraps the verified portable bundle in SquashFS and prepends the
[AppImage type 2 runtime](https://github.com/AppImage/type2-runtime/releases/tag/20251108).
The script checks the runtime's SHA-256 before packaging. For a native build
with a local copy, set `INKRAIL_APPIMAGE_RUNTIME` to the path of the matching
`runtime-x86_64` or `runtime-aarch64` file from that release.
Both portable formats include .NET and use the system's glibc 2.39+, GTK 3,
WebKitGTK 4.1 (2.40+) and GStreamer. See [START-HERE.txt](../packaging/linux/START-HERE.txt)
for launch commands and dependencies.

The GTK host serves the shared editor and media from a private URI scheme. It uses a per-launch token for native requests, GTK file choosers, and WebKit's print-to-file backend for PDFs. Saves and library operations run off the GTK main thread. System packages install under `/opt/inkrail` and register a desktop entry.

To run the packaged editor checks on a headless Linux machine:

```bash
sudo apt-get install xvfb xauth dbus-x11 poppler-utils gstreamer1.0-plugins-good python3-cryptography weston
dotnet run --project packaging/windows/tests/StorageChecks.csproj -c Release
dotnet run --project packaging/linux/tests/PreviewProfileChecks.csproj -c Release
dbus-run-session -- xvfb-run -a bash packaging/linux/tests/check-package.sh dist/Inkrail-Linux-x64.tar.gz
dbus-run-session -- xvfb-run -a bash packaging/linux/tests/check-package.sh dist/Inkrail-Linux-x64.AppImage
dbus-run-session -- bash packaging/linux/tests/check-wayland.sh dist/Inkrail-Linux-x64.tar.gz
```

Use the arm64 packages on ARM64. The AppImage check runs the embedded runtime with
`--appimage-extract` so it works without FUSE, verifies the desktop files and
manifest, and launches `AppRun` with a fresh profile to test saving and exporting.

To check the NVIDIA renderer, run the packaged test from a terminal in a real
NVIDIA Wayland desktop session. This exercises the driver's rendering path
that the software-rendered Weston checks cannot cover.

```bash
GDK_BACKEND=wayland bash packaging/linux/tests/check-package.sh dist/Inkrail-Linux-x64.tar.gz
```

After installing the matching `.deb`, install `openbox`, `wmctrl`, `xdotool`, and `x11-utils` to check real keyboard input, full screen and save on close. These commands use temporary profiles.

```bash
dbus-run-session -- xvfb-run -a bash packaging/linux/tests/check-installed.sh
dbus-run-session -- xvfb-run -a bash packaging/linux/tests/check-installed.sh --wayland
```

To exercise the packages in clean Debian 13 and Fedora 44 containers,
substitute the architecture you built in the commands below. These checks
launch the desk, export a PDF and reopen saved writing.

```bash
bash packaging/linux/tests/check-distro.sh debian x64
bash packaging/linux/tests/check-distro.sh fedora x64
bash packaging/linux/tests/check-user-install.sh dist/Inkrail-Linux-x64.tar.gz
```

## GitHub release files

The **Build and release Inkrail** workflow builds and verifies the following packages.

| Release asset | Target |
| --- | --- |
| `Inkrail.zip` | Intel and Apple silicon Macs running macOS 13 Ventura or later |
| `Inkrail-Windows-x64.zip` | Windows on Intel or AMD x64 |
| `Inkrail-Windows-arm64.zip` | Windows on ARM64 |
| `Inkrail-Linux-x64.{AppImage,tar.gz,deb,rpm}` | x86-64 Linux |
| `Inkrail-Linux-arm64.{AppImage,tar.gz,deb,rpm}` | ARM64 Linux |

The README and GitHub Pages link to release assets under `releases/latest/download/`. Keep the asset names stable or update both pages if a filename changes.

Pull requests, pushes to `main` and tag pushes produce downloadable workflow artifacts. To build a feature branch before opening a pull request, select the branch under **Actions → Build and release Inkrail → Run workflow**.

To publish, push a new `vX.Y.Z` tag on the release commit. Once the native checks, archive verification and applicable [Homebrew checks](#homebrew-cask) pass, the workflow attaches the packages directly to that tag’s GitHub Release. It creates the release if needed. Re-running the workflow for the same tag replaces the corresponding release assets.

After the Windows x64 ZIP is published, run **Build Inkrail MSIX** separately. Enter the exact new GitHub tag in `release_tag`. For `package_version`, use a `Major.Minor.Build.0` version higher than the last submission in Partner Center. Both fields require an explicit value.

The workflow verifies the file manifest and also applies the editor and sound updates when packaging the older Go-based Windows ZIP. The Store manifest requests `unvirtualizedResources` so letters under AppData survive uninstall. Include that purpose when submitting the restricted capability to Partner Center.

To exercise the Store upgrade on Windows, create letters in the default and a
custom library with the old package in a disposable Windows account. Install
the updated package over it using the same identity and open Inkrail once.
Check the letters after the upgrade, then uninstall and verify their contents
directly in both library folders.

To check ratings on Windows, use a Store installation built from a release that includes the review command. Choose **Alt+F → Rate and review Inkrail…** and cancel the Microsoft Store dialog. Check that focus returns to the letter without opening another window. A portable build, or a Store build where Windows cannot show the in-app dialog, should open Inkrail’s review form in Microsoft Store. Dismiss it without submitting a test review.

### Homebrew cask

The [Homebrew tap](https://github.com/Aaryanverma/homebrew-inkrail) hosts [`Casks/inkrail.rb`](https://github.com/Aaryanverma/homebrew-inkrail/blob/main/Casks/inkrail.rb). The app ZIP stays in [Inkrail releases](https://github.com/Aaryanverma/inkrail/releases). Use `brew tap aaryanverma/inkrail` for a new installation. If the tap still points to the app repository, [switch it to the dedicated repository](https://github.com/Aaryanverma/homebrew-inkrail#switch-from-the-old-tap) before checking for updates.

**Before the first release**, add `HOMEBREW_TAP_TOKEN` as an [Actions repository secret in Inkrail](https://github.com/Aaryanverma/inkrail/settings/secrets/actions). Use a fine-grained personal access token scoped to `Aaryanverma/homebrew-inkrail` with **Contents → Read and write**. The token owner must be able to push to the tap’s `main` branch. The release job uses the built-in `GITHUB_TOKEN` to publish the app packages.

Before creating a stable release or replacing its assets, [Build and release Inkrail](../.github/workflows/macos.yml) checks the token, checks out the tap, and runs [the updater](../scripts/update-homebrew-cask.py) from the tagged Inkrail commit. If the cask changes, the job tests push access with a dry run. If a check fails, correct the configuration and rerun the job. Existing release assets stay untouched.

After the GitHub release assets are published, the job pushes the prepared version and SHA-256 of `Inkrail.zip` to the tap’s `main` branch. It skips drafts, prereleases, and older versions. A rerun for the same version updates the checksum only if the ZIP changed.

**After a cask change**, check the tap’s [Homebrew workflow](https://github.com/Aaryanverma/homebrew-inkrail/actions/workflows/homebrew.yml). It installs the published ZIP, verifies the signature and both Mac architectures, then uninstalls the app. To compare the cask with the latest stable release, run `brew livecheck --cask aaryanverma/inkrail/inkrail`.

**If publishing the cask fails**, the app release remains available. Check the token and the tap’s branch rules. To update manually, copy the version and SHA-256 from the release job summary into `Casks/inkrail.rb` in `Aaryanverma/homebrew-inkrail` and open a pull request there. If you replaced the ZIP separately, calculate the checksum from the published file.

### Release checks

The native hosts request `https://api.github.com/repos/Aaryanverma/inkrail/releases/latest` only on a manual check. They compare the numeric components of stable tags such as `v0.2.0` locally. A preview such as `0.2.0-rc.1` can upgrade to `0.2.0`. Mark previews as prereleases on GitHub so they stay out of the stable feed. The browser opens a fixed Inkrail releases URL only when the user chooses to visit it. Store builds direct users to Microsoft Store without querying GitHub.

Tagged builds use the release tag. To test another installed version locally, set `INKRAIL_VERSION` before packaging. The Mac app reads its bundle metadata, including any preview suffix in `InkrailReleaseVersion`. Windows and Linux include `version.txt` alongside the executable and cover it in `files.sha256`. Local packages use `CFBundleShortVersionString` in `packaging/Info.plist` by default. Keep the .NET executable version in `packaging/Directory.Build.props` in sync with it.

Run `swift test --filter ReleaseCheckTests` and `dotnet run --project packaging/windows/tests/StorageChecks.csproj -c Release` to check release comparisons and error handling with simulated GitHub responses.

## Make it yours

Open **Make it yours** with **⌘,** on Mac or **Ctrl+,** on Windows and Linux.

| Tab | Choices |
| --- | --- |
| Paper | Sheet or Paper roll, paper colour, texture and detail, embossing and relief, margin style, starting position and margin width |
| Type | Twelve typefaces including four handwriting styles, type size, ribbon colour, ink darkness, worn ribbon and ink buildup |
| Machine | Twelve capsule styles, Classic capsule colours and rail finishes |
| Desk | Six materials, three lamp presets, Fireplace and Rainy window, desk objects, and options to widen the paper or hide the typewriter in Focus Mode |
| Sound | Six evolving ambient sounds and six typewriter sound profiles with independent volume and playback controls |
| Light | Night writing, lamp intensity and warmth, with a live preview |
| Storage | Current letters folder, Open in the system file manager, and Change Location to a new or empty folder |
| Updates | Installed version and a manual release check, or a link to Microsoft Store |

Paper textures are **Classic**, **Smooth**, **Laid** and **Cotton**. Use
**Texture detail** to adjust the surface where applicable. Embossing offers
**None**, **Botanical**, **Monogram**, **Sunburst** and **Maker’s mark**, with a **Relief** control.
**Margin style** offers **None**, **Botanical**, **Ledger**, **Art Deco** and **Celestial**.
Use **Wide margins** to adjust the writing area independently of the decoration.

The fireplace uses a silent crop of [Pixabay’s CC0 fireplace footage](https://www.pexels.com/video/burning-charcoal-fire-854692/).
The source movie lives in `scripts/fixtures/desk-fireplace.mp4`. Run
`python3 scripts/generate-hearth.py` with FFmpeg and libwebp to rebuild
the two 10 × 10 WebP frame sheets and `desk-hearth.bin`. Each frame is
256 × 240 pixels, so the two sheets together take about 49 MB when
decoded at four bytes per pixel. If you resize the frames, update both
`DeskScenery.swift` and `hearth.js` to match.

The generator matches the motion of the two flames and the coals separately and
crossfades at similar frames. The stationary logs hide the joins.
The accompanying light on the bricks and floor follows the average
brightness of each group of four composed frames.

The 30-minute sequence starts at a random point and wraps continuously.
Each 24 fps frame uses ten bytes. The first nine store a source index,
destination index and blend weight (0–255) for each of the upper flame,
right flame and coals. Byte ten holds the shade percentage. Run
`python3 scripts/generate-hearth.py --check` to check the edit and
verify that no four-second pair of flame sequences recurs in that half hour.
Individual flame gestures still recur. Mac uses Core Animation layers.
Windows and Linux composite the same frames on a canvas. The desk
and settings preview share the source images. Both renderers use
`desk-fireplace.png` when motion is reduced or the frames are unavailable.
A separate rain animation runs over the
[wet glass](../Sources/Inkrail/Resources/desk-rainy-window.png) behind the wooden sash.
Both animations switch to still artwork when the window loses focus,
even if it remains visible beside another app. Ambient sound continues.

The two 1536 × 1024 studies scale uniformly with the height of the app window.
On wide screens the plain wall between the shelves and the opening expands
horizontally. In portrait, the inner edges of the side panels tuck behind
the paper so the shelves, fireplace and window keep their proportions.
The outer crop keeps the flames and raindrops visible.
Keep the pixel coordinates for the openings and
stretchable wall in `DeskSceneLayout.swift`, `DeskScenery.swift`, `desk-scene.js`
and `desk.css` aligned with the artwork.

<details>
<summary>Desk artwork prompts for the built-in image generator</summary>

[Hearth study](../Sources/Inkrail/Resources/desk-hearth-study.png)

A single beautiful photorealistic fine-grained cinematic photograph of a very cozy writer’s study on a winter night. WIDE landscape 3:2 full bleed. Front elevation, eye-level camera perpendicular to a single flat wall, verticals straight, floorboards at the bottom of frame. A big, deeply built-in, worn dark honey oak and aged terracotta brick English fireplace dominates the LEFT THIRD of this photograph, center of the actual firebox at 20% across the image from left and 66% down. Square corners, wide dark slab hearth projecting onto a real worn polished wooden floor, chunky antique timber mantel halfway up the wall, slightly asymmetrical stack of antique leatherbound books and a vintage tarnished brass candlestick with unlit candle resting on it, subtle natural plaster texture above. The key to this photograph is THE FIREBOX IS A PERFECTLY RECTANGULAR FLAT PITCH BLACK EMPTY OPENING, square corners, framed by soot-darkened bricks. The black void should be large, very dark black and unobstructed, about as wide as it is tall. We are adding footage later, so no flames or logs or grate inside. Despite invisible fire, beautiful soft warm orange and gold FIRELIGHT washes across bricks inside the opening and pools naturally onto the wood floor in front and reflected on the mantel edges, glowing grazed textures, soft dark shadows, moody cinematic low light. The central half of the photograph is empty, uninterrupted very dark desaturated warm charcoal painted plaster wall with low dark oak wainscoting and a wooden skirting board behind. At far RIGHT edge only a dim tall built-in oak bookcase filled with well-used old leather books receding into shadow, subtle warm reflected firelight on some vintage book spines, and a very soft folded dark olive throw over part of a worn leather reading chair disappearing out of frame bottom right. Cinematic, exquisite lived-in atmosphere, deeply shadowed, rich patina, subtle analog film color. The room fills the frame, photographed straight on, no perspective tilt. Floor is bottom 18 percent of the image. No visible ceiling, windows, people, text, lettering, big foreground objects, desk, paper, screens, graphics or watermarks. No light source other than glow cast by unseen fire.

[Rainy study](../Sources/Inkrail/Resources/desk-rain-study.png)

Exquisite cinematic photograph of a cozy writer's study at blue hour on a rainy evening, wide 3:2 horizontal full bleed. Eye-level view facing a single straight interior wall dead square on, all lines perpendicular and exactly vertical or horizontal. Low-key lighting, dark charcoal plaster wall with dark oak wainscoting and small area of timeworn wood floor at the bottom. On the RIGHT THIRD of the image, a very large tall beautifully recessed rectangular dark oak four pane sash window, frame nearly touching the top of the image, bottom sill about three quarters of the way down. The center of the actual glass is 80% from the left. Broad, deep wooden window embrasure, thick worn vintage wooden sill extending inward, subtle brass hardware, glass divided by one single slender vertical and one horizontal central wooden glazing bar forming four LARGE, simple perfectly rectangular glass panes looking out on an out-of-focus dark misty blue twilight, trees, distant golden bokeh lights. Keep glass absolutely unobstructed and all window edges straight for compositing. Window is a substantial architectural opening set deep IN the wall. Moody steel blue daylight from the rainy evening comes in through the glass and spills across the wall, picks out the worn edges and wood grain of the window recess and the sill, and pools softly on the dark polished wooden floor. At the very far right edge a heavy textured charcoal blue drape hangs to floor, drawn well back to the right clear of the glass. At the far LEFT edge a tall shadowed built-in walnut bookcase filled with old books, a small brass table lamp with glowing warm pleated linen shade casting a very gentle pool of warm light over a small stack of well-thumbed antique books and a steaming dark ceramic cup on a vintage side table, almost lost in shadow. The middle half of the image is quiet, empty dark warm charcoal plaster wall, lower dark walnut wainscoting, completely plain. Premium interior film still, intimate, tranquil, tactile details, aged patina, very natural chiaroscuro, cool blue and a single subtle amber light to the far left. No other furniture. No big foreground desk, papers, people, text, watermark, graphics, angled perspective, or ceiling. Just one window on the right. The frame is a real room from edge to edge.

[Rainy window background](../Sources/Inkrail/Resources/desk-rainy-window.png)

Photorealistic landscape photograph, 3:2 horizontal. Looking straight through the large rain-soaked window of a writer's study at blue hour. Extreme close focus on the surface of the glass, with hundreds of beautifully detailed, crisp, irregular crystal beads of rain water in many sizes clinging to the glass, tiny fine condensation and a few thin traces of water winding vertically. Droplets have real dark edges, little inverted blue sky reflections and glints of gold. Beyond the rain-covered pane, very softly out of focus are old slate blue rooftops and trees on a quiet leafy residential street, a few soft warm golden amber lit windows, reflections on wet pavement, gentle optical bokeh from streetlights. Restrained and intimate. Muted dark petrol teal and blue gray tones, warm lights scattered at left and right, moody twilight coming through, rich shadows at bottom. Pay special attention to the outer left and right edges, keep rain details crisp and warm lights there, center stays quiet. Glass extends edge to edge. No frames or dividers, no windowsill, no interior elements, no people, no typography, no text, no UI, no effects. Realistic subtle color grading and very shallow depth of field.

</details>

The desk, app icons and website share the lettering in [inkrail-mark.svg](assets/inkrail-mark.svg).
After editing the lettering or keytop artwork, run `python3 scripts/generate-logo.py` with
ImageMagick 7, Pillow and NumPy installed to update the bundled PNGs, GitHub Pages app icon,
and Windows icon.

The writing font setting keeps the same ID on all platforms. Mac uses its native
faces. Windows and Linux bundle the following families for the editor, placeholder,
previews, printing and interactive letters. The picker shows the family in use.

| Mac | Windows and Linux |
| --- | --- |
| Courier | Courier Prime |
| American Typewriter | Roboto Serif |
| Menlo | IBM Plex Mono |
| Georgia | Gelasio |
| Courier New | Cousine |
| Typewriter Light | Roboto Serif Light (weight 300) |
| Typewriter Condensed | Roboto Serif Condensed (width 75%) |
| Monaco | Inconsolata |

All three platforms use the same **Caveat**, **Kalam**, **La Belle Aurore** and
**Oooh Baby** files. The Mac app registers these four for its own process.
Handwriting skips per-key ribbon effects to preserve ligatures and contextual
forms. Switching fonts keeps the saved ribbon settings.

Interactive letters include the required font files and license for offline
reading. Mac exports prefer the original local face, with the corresponding
bundled family as a fallback. RTF requires the recipient to have the family
installed and may lose variable weight and width settings. Characters missing
from a family use the reader's system fallback.

All three apps and the offline reader use the same WOFF2 faces, including
Cinzel Decorative Bold for the wax seal. The WOFF2 files and SIL Open Font
Licenses are in `Sources/Inkrail/Resources`. Keep the original TrueType
files in `scripts/fonts` so they stay out of the app bundles.
For the new families, use [Google Fonts](https://github.com/google/fonts/tree/main/ofl)
and omit the bracketed axis list from filenames. To reproduce the smaller
Roboto Serif files with fontTools 4.60.2, run the following for both the upright
and `-Italic` versions. This retains the width and weight axes and all glyphs.

```sh
fonttools varLib.instancer 'RobotoSerif[GRAD,opsz,wdth,wght].ttf' GRAD=0 opsz=20 -o RobotoSerif.ttf
fonttools varLib.instancer 'RobotoSerif-Italic[GRAD,opsz,wdth,wght].ttf' GRAD=0 opsz=20 -o RobotoSerif-Italic.ttf
```

Each saved `Page` represents one letter. Its text uses a form feed (U+000C)
between sheets. Formatting offsets refer to the entire UTF-16 string on disk.
The native and web editors work with local ranges on the selected sheet.
Exporters process sheets in order and reset Markdown block styles at each
break. Markdown marks boundaries with `<hr data-inkrail-page-break>` on its
own line. Text export puts each form feed on its own line.

**Export Letter as PDF…** uses the current writing width, type, ink and paper.
Each manual page starts on a fresh sheet. A wax seal appears
after the last line on the final sheet. **Export Text-Only PDF…** uses the same
writing width with black text on a plain page. Both text-only PDF and RTF
keep the typeface, size, paragraph styles and inline formatting. They omit
the stationery, ink effects and seal. A plain-text export includes the seal
inscription. Markdown preserves its inscription, shape and color for reimport.

For an uneven old-typewriter impression, open **Type → Ribbon & ink**, enable
**Worn ribbon** and raise **Ink buildup**. Some letters gain extra weight and
darker pooled ink, while others strike lightly, with small registration shifts.
The Type tab's live sample uses the same native ink renderer as the editor.
At 0% buildup, only light pressure/registration variation remains; turn Worn
ribbon off for even native text. Ink buildup defaults to 55%, and an existing
Worn ribbon off setting stays off. Patterns are deterministic, so the ink does
not flicker when redrawn. The treatment changes drawing only, keeping native
text advances, selection and editing. Complex graphemes, ligatures, emoji and
active composition retain native rendering.

Each machine has three individually recorded keystrokes, a space bar, a
backspace, a margin bell and a carriage return. Classic uses a Hermes
Precisa 305, Soft a damped Hermes 3000, Royal a Quiet De Luxe, Vintage a
1930s manual, Portable a Hermes Baby and Electric an IBM Selectric II.
The app ships 27 edited recording excerpts and 15 sounds designed for
actions missing from the recordings. All 42 play offline. [Recording credits](../Sources/Inkrail/Resources/Sound-Credits.txt)

The bell rings as a keystroke
crosses the warning point, about seven character widths from the margin.
With proportional fonts, the exact number of letters that fit depends on
their widths. The carriage slides and hits its stop on Return or a soft wrap.
**Preview sound** plays the keys, space bar, bell and return at the selected volume.
The speaker button mutes these sounds independently of ambient playback.

Each of the six ambient sounds stores 24 seconds of stereo material in one
WAV. The app loads only the selected sound. `ambient-scenes.json` describes
the time ranges for each layer, in seconds. Continuous textures overlap
with equal-power fades. Complete events such as waves, fire pops and
cricket calls play at varying intervals. Each cricket rests for 6–14 seconds
after a group of calls. Train keeps a steady beat and
changes the wheel sounds. Each group uses all its variants before
reshuffling. The overall level changes gradually by up to 10%.
The native mixer queues short PCM buffers. Windows and Linux schedule
the same layers against the Web Audio clock. Playback continues until
you stop it, choose another sound, or enter Focus Mode. Leaving Focus Mode
doesn't restart playback.

Only the preset and volume are saved. They default to Rain and 25%, with
playback off at launch. Choosing Fireplace or Rainy window through a preset
or the Desk finish menu selects Fire or Rain and starts it at the saved
volume. Zero volume keeps playback off. Repeating a preset leaves its
playing scene uninterrupted or starts it again after a manual stop.
Saved Night and Bonfire selections now open as
Quiet night and Fire respectively. Ambient audio stays out of letter exports.
Run `python3 scripts/check-sounds.py` to check the WAVs and layer metadata. Run
`bash scripts/check-sounds-native.sh` after building the Mac app to verify
decoding and render 48 seconds per scene without an audio device. Running
`python3 scripts/generate-ambience.py --output .build/ambience` renders
all six sound banks and their shared playback instructions.

<details>
<summary>Recreate the source for the Fire sound bank</summary>

Save the [high-quality MP3](https://cdn.freesound.org/previews/508/508844_1934171-hq.mp3)
of [AugustSandberg’s CC0 cabin fireplace recording](https://freesound.org/people/AugustSandberg/sounds/508844/)
as `.build/ambience/fireplace.mp3`. The following FFmpeg command uses
seconds 14 through 38.5 of the recording and overlaps the ends by half a second.
Save the resulting WAV as `scripts/fixtures/fire-source.wav` for the generator.
The app ships the generated bank and needs no network access or FFmpeg.

```sh
ffmpeg -i .build/ambience/fireplace.mp3 -af '
  pan=stereo|c0=c0|c1=0.67*c1,highpass=f=59,equalizer=f=250:t=q:w=0.8:g=5,
  treble=f=3500:g=1,volume=22dB,alimiter=limit=0.235:level=0:attack=3:release=45:latency=1,
  aresample=22050,atrim=start=14:end=38.5,asetpts=PTS-STARTPTS,asplit[body][intro];
  [body]atrim=start=0.5,asetpts=PTS-STARTPTS,afade=t=out:st=23.5:d=0.5:curve=qsin[tail];
  [intro]atrim=end=0.5,afade=t=in:d=0.5:curve=qsin,adelay=23500:all=1[head];
  [tail][head]amix=inputs=2:normalize=0' \
  -ar 22050 -ac 2 -c:a pcm_s16le -fflags +bitexact -map_metadata -1 \
  .build/ambience/fire-source.wav
```

</details>

Saved Office and Crisp selections open as Royal and Vintage respectively.
On a fresh v0.2.0 install, the ivory paper uses **Classic** texture at **70%**
detail and **Maker’s mark** at **70%** relief, with **Margin style** set to
**None**. The slider is **Walnut** with a matching
**Brass** rail. **Classic** sounds start at **55%** volume. Turning on night
writing lights the lamp at **85%** intensity and **55%** warmth. The default
writing font is **Courier** on Mac and **Courier Prime** on Windows and Linux.

## Desk finishes and wider Focus Mode

Open **Make it yours (⌘,) → Desk** and choose **Leather study** for a warm
leather surface and paired bronze lamps, **Walnut study** for satin walnut
with the same lamps, or **Warm oak** for honey oak and two linen-shaded lamps.
These three presets change only the desk finish and objects. **Fireplace** and
**Rainy window** keep the selected desk objects and start their matching ambient sound at the saved volume. All five presets
preserve your paper, embossing, roll, ink and lamp settings.

When a room has visible desk objects, a walnut tabletop fills the bottom 18%
of the window. The fireplace stays on the left and the window stays on the
right. The room and its animated opening move up together to clear both
lamps. The tabletop disappears when you select **None**, narrow the window
until the objects tuck away, or enter Focus Mode. Run
`bash scripts/check-writing-desk.sh --scene-objects-only` on macOS to check
the writing desk and settings preview at several sizes.

You can also mix **Charcoal**, **Walnut**, **Felt**, **Linen**, **Honey Oak** or
**Leather** with **Paired bronze lamps**, **Paired linen lamps**, **Botanical sprig**,
**Paperclip**, **Envelope** or **None**. The wooden surfaces use muted,
interrupted fibres and pores rather than repeating waves. Leather has an
original cached height-field texture with fine creases and surface shading.
The lamps use original three-dimensional models with bronze reflections or
woven linen, rendered locally into transparent artwork. The development-only
generator is `scripts/render-desk-lamps.sh`; no 3D engine runs in the app.
Small objects use folded paper, subtle metal glints and individually shaped leaves.

The paired lamps cast broad, soft pools onto the material and grazing light
along both paper edges, using the same warmth/intensity mapping as the capsule.
One layout anchors the modeled shade, emitter, desk pool and paper highlight.
Light fades within the outer 42 points, before the narrowest writing inset;
paper geometry, embossing and native text remain intact. Night writing reveals
paper grain inside that same edge field. This is a coordinated lighting
approximation, not a real-time physical simulation.

Night writing draws the selected ribbon colour, ink strength and worn strikes
on the tinted paper, then shades both paper and ink with 80% black. The capsule
opens a warm pool in that shadow as the carriage moves. Paired lamps add a
softer glow at the edges.

The default is a charcoal desk with no objects. The six material finishes use
procedural surfaces, locally rendered lamp artwork and small vector objects.
Only Fireplace and Rainy window animate the scenery. Lamp bodies stay outside
the paper and their light can reach its margins.
Objects and their light tuck away in narrow windows. A live settings preview uses
the same desk and paper components.

**Focus Mode (⇧⌘F)** widens the sheet from 720 to at most 960 points when the
window has room. At the default 1080-point window, 60-point borders remain on
both sides. **Desk → Wider paper in Focus Mode** can restore the original
width. Small windows retain the existing 52-point side inset.

The actual editor reflows at the new width; font size, inner margins, paper
height, embossing size and vertical roll geometry stay the same. The curved
shoulders continue to follow the paper width. Width changes in one native
layout step, avoiding stretched artwork or
repeated animated text wrapping. Focus temporarily uses the quiet charcoal
background and hides desk accents and margin artwork. Text insets and exported
stationery keep their settings. Leaving Focus restores the selected finish,
accent, margin style and regular sheet width. Paper, ink, lamp and sound preferences remain
independent; all decoration stays outside the editable text system.

**Desk → Hide typewriter in Focus Mode** is off by default. When enabled,
Focus Mode hides the rail and capsule and gives the editor 88 extra points
above the controls. Night writing uses steady light across the sheet with
the selected warmth and intensity. The sound setting stays independent.

## Paper roll

Open **Make it yours (⌘,) → Paper → Page layout → Paper motion → Paper roll**.
**Start writing → Top or Bottom** remains available for both paper modes.
Top begins near the upper margin, advances downward, and feeds once the lower
writing band is reached. Bottom starts at the lower writing band and feeds
from the first new line. Lines feed in a short eased movement, and older lines flatten and
narrow as they pass over the stationary curved upper edge. Texture and
embossing use the same paper curve. The capsule returns quickly to the next
line. Reduce Motion makes the feed and carriage movement immediate.

**Paper roll** and **Bottom** are the defaults. Switching paper
motion keeps the chosen starting position. **Curved upper corners** now uses
longer tapered shoulders, a shallow bowed lip and softer light across the
paper's bend. Turn it off to retain the simple rectangular edge.

## Automatic paper feed and starting position

Open **Make it yours** with **Command-comma (⌘,)**, then choose
**Paper → Page layout → Start writing → Top or Bottom** in either paper mode.

- **Top** starts near the top of the paper. Lines advance downward until
  they reach the lower writing band, then the paper feeds upward automatically
  as you continue writing.
- **Bottom** starts near the lower part of the paper. As you type or delete
  lines, the text feeds upward or back down to keep the insertion line near
  the lower writing band, with the capsule and rail below it.

You can still scroll to read and select earlier text. Resuming typing brings
the active line into view; Bottom places it at the writing band. The grain,
embossing and upper paper edge move with the native scroll position. This
setting applies to the desk; switching it changes layout, not the content or
order of your letters. It
does not insert blank lines into saved notes or exports.

## Slider styles

Open **Make it yours** with **Command-comma**, then **Machine → Slider styles**.
There are twelve designs for the moving typewriter capsule and rail. The six
original styles remain, alongside six new material and decorative choices:

| Style | Material treatment |
| --- | --- |
| Classic | Original capsule and its five colour swatches |
| Brushed Steel | Satin metal, rounded rectangular body, machined grip ribs |
| Champagne | Muted gold, Art Deco lines, inset diamond badge |
| Walnut | Procedural wood grain, brass nameplate and small screw heads |
| Porcelain | Rounded ivory ceramic, subtle speckling, sage inset |
| Midnight | Graphite housing, fine gold outline and monogram |
| Rose Quartz | Blush pearlescent finish |
| Sea Glass | Frosted teal with cool highlights |
| Lavender | Soft lilac enamel |
| Racing Green | Deep green with brass detailing |
| Copper | Warm hammered metal |
| Wildflower | Cream enamel with original floral decoration |

Tiles and previews reuse the actual desk components. Pick a style to apply it;
no restart or Apply button is needed. New styles use a coordinated rail by
default. Disable **Match rail to style** to choose Steel, Brass or Charcoal.
Your old Classic capsule colour and manual rail selection are kept separately;
returning to Classic restores those choices. Paper, ribbon, sound and the
night lamp's warmth/intensity are not changed by style selection.
