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

From the repository root on macOS with Xcode selected, run `swift test` for the
core models, preferences and storage. If a Command Line Tools installation
reports a missing `XCTest` module, use the full Xcode toolchain for this suite.
The standalone `bash scripts/check-storage-model.sh` checks autosave, recovery
and native editing with the Command Line Tools. Run `bash scripts/check-letter-pdf.sh` to check
line wrapping, pagination and seal placement in the native PDF renderer,
verify text-only PDFs omit artwork and check RTF formatting after reopening.
Run `bash scripts/check-interactive-letter.sh` to generate sample HTML letters
in `.build/interactive-letter-check/` and check the seal, stationery, text
escaping and private-title handling in the Mac exporter. Add `--reader` to
check the stationery and seal at phone width in WebKit with page scripts
disabled, then exercise the classic unfold, all four optional effects, and the password prompt with scripts enabled. The Windows
packaged editor check exercises the same HTML template through the Windows exporter.

Password-protected exports encrypt the entire rendered UTF-8 HTML document
using AES-256-GCM with a fresh 12-byte IV and a 16-byte authentication tag.
Both exporters derive the key from the exact UTF-8 passphrase using
PBKDF2-HMAC-SHA256 with 600,000 iterations and a fresh 16-byte salt. The outer
HTML holds the version, salt, IV and ciphertext with the tag appended. The
offline reader shows a generic sealed envelope. Activating it prompts for
the passphrase. Successful decryption starts the opening animation.
On Windows, run `dotnet run --project packaging/windows/tests/StorageChecks.csproj --configuration Release`
to check the library and upgrade paths.

## Build on Linux

On an x86-64 or ARM64 machine running Ubuntu 24.04, install the .NET 10 SDK and the native build tools, then run the build from the repository root.

```bash
sudo apt-get update
sudo apt-get install dotnet-sdk-10.0 build-essential pkg-config python3 libwebkit2gtk-4.1-dev rpm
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

The build writes a portable archive, Debian package, and RPM for each selected CPU to `dist/`. Set `INKRAIL_VERSION` to stamp a release version, such as `0.2.0`. Otherwise the build uses the last reachable release tag. GTK 3, WebKitGTK 4.1 (2.40+), GStreamer, and a graphical session are required to run the desk. See the bundled `START-HERE.txt` for portable installation.

The GTK host serves the shared editor and media from a private URI scheme. It uses a per-launch token for native requests, GTK file choosers, and WebKit's print-to-file backend for PDFs. Saves and library operations run off the GTK main thread. System packages install under `/opt/inkrail` and register a desktop entry.

To run the packaged editor checks on a headless Linux machine:

```bash
sudo apt-get install xvfb xauth dbus-x11 poppler-utils gstreamer1.0-plugins-good python3-cryptography weston
dotnet run --project packaging/windows/tests/StorageChecks.csproj -c Release
dotnet run --project packaging/linux/tests/PreviewProfileChecks.csproj -c Release
dbus-run-session -- xvfb-run -a bash packaging/linux/tests/check-package.sh dist/Inkrail-Linux-x64.tar.gz
dbus-run-session -- bash packaging/linux/tests/check-wayland.sh dist/Inkrail-Linux-x64.tar.gz
```

Use the arm64 archive on ARM64. The test drives the actual desk with a fresh profile and verifies its saved letters and exported files.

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
| `Inkrail-Linux-x64.{tar.gz,deb,rpm}` | x86-64 Linux |
| `Inkrail-Linux-arm64.{tar.gz,deb,rpm}` | ARM64 Linux |

Pull requests and branch pushes produce downloadable workflow artifacts. To publish, push a `v`-prefixed tag on the release commit, for example `git tag v0.2.0` followed by `git push origin v0.2.0`. Once the native checks and archive verification pass, the workflow attaches the packages directly to that tag’s GitHub Release. It creates the release if needed. Re-running the workflow for the same tag replaces the corresponding release assets.

The **Build Inkrail MSIX** workflow separately creates a Microsoft Store package from an x64 release ZIP. It verifies the file manifest and also applies the editor and sound updates when packaging the older Go-based Windows ZIP. The Store manifest requests `unvirtualizedResources` so letters under AppData survive uninstall. Include that purpose when submitting the restricted capability to Partner Center.

To exercise the Store upgrade on Windows, create letters in the default and a
custom library with the old package in a disposable Windows account. Install
the updated package over it using the same identity and open Inkrail once.
Check the letters after the upgrade, then uninstall and verify their contents
directly in both library folders.

### Homebrew cask

This repository doubles as the [Homebrew tap](https://docs.brew.sh/Taps) for [Inkrail on macOS](../README.md#macos). Homebrew reads [`Casks/inkrail.rb`](../Casks/inkrail.rb) from the default branch.

After publishing a stable release, copy the `version` and `sha256` lines from the release workflow summary into the cask and merge the change alongside the download links. Use the checksum of the published `Inkrail.zip`. A local build has different bytes. Refresh the checksum if you replace the ZIP for the same tag. Skip previews and older releases.

The **Check Homebrew cask** workflow installs the pinned release from the proposed tap, checks the app signature and both architectures, then uninstalls it. To check for a newer stable release after [tapping the repository](../README.md#macos), run `brew livecheck --cask aaryanverma/inkrail/inkrail`.

### Release checks

The native hosts request `https://api.github.com/repos/Aaryanverma/inkrail/releases/latest` only on a manual check. They compare the numeric components of stable tags such as `v0.2.0` locally. A preview such as `0.2.0-rc.1` can upgrade to `0.2.0`. Mark previews as prereleases on GitHub so they stay out of the stable feed. The browser opens a fixed Inkrail releases URL only when the user chooses to visit it. Store builds direct users to Microsoft Store without querying GitHub.

Tagged builds use the release tag. To test another installed version locally, set `INKRAIL_VERSION` before packaging. The Mac app reads its bundle metadata, including any preview suffix in `InkrailReleaseVersion`. Windows and Linux include `version.txt` alongside the executable and cover it in `files.sha256`. Local Windows packages use the version in `packaging/Info.plist` by default. Linux uses the package version.

Run `swift test --filter ReleaseCheckTests` and `dotnet run --project packaging/windows/tests/StorageChecks.csproj -c Release` to check release comparisons and error handling with simulated GitHub responses.

## Make it yours

Open **Make it yours** with **⌘,** on Mac or **Ctrl+,** on Windows and Linux.

| Tab | Choices |
| --- | --- |
| Paper | Sheet or Paper roll, paper colour, texture and detail, embossing and relief, margin style, starting position and margin width |
| Type | Twelve typefaces including four handwriting styles, type size, ribbon colour, ink darkness, worn ribbon and ink buildup |
| Machine | Twelve capsule styles, Classic capsule colours and rail finishes |
| Desk | Six finishes, paired desk lamps or small decorative objects, Leather study/Walnut study/Warm oak scenes, and options to widen the paper or hide the typewriter in Focus Mode |
| Sound | Classic, Soft, Royal, Vintage, Portable or Electric, plus mute, volume and a preview button |
| Light | Night writing, lamp intensity and warmth, with a live preview |
| Storage | Current letters folder, Open in the system file manager, and Change Location to a new or empty folder |
| Updates | Installed version and a manual release check, or a link to Microsoft Store |

Paper textures are **Classic**, **Smooth**, **Laid** and **Cotton**. Use
**Texture detail** to adjust the surface where applicable. Embossing offers
**None**, **Botanical**, **Monogram**, **Sunburst** and **Maker’s mark**, with a **Relief** control.
**Margin style** offers **None**, **Botanical**, **Ledger**, **Art Deco** and **Celestial**.
Use **Wide margins** to adjust the writing area independently of the decoration.

The desk, app icons and website share the lettering in [inkrail-mark.svg](assets/inkrail-mark.svg).
After editing the lettering or keytop artwork, run `python3 scripts/generate-logo.py` with
ImageMagick 7, Pillow and NumPy installed to update the bundled PNGs, GitHub Pages app icon,
and Windows icon.

The original typefaces are **Courier**, **American Typewriter**, **Menlo**, **Georgia**,
**Courier New**, **Typewriter Light**, **Typewriter Condensed** and **Monaco**.
The Mac app uses American Typewriter's Light and Condensed faces when installed.
Windows and Linux bundle Courier Prime for the Courier choice. Inkrail uses local fallbacks
when a face is unavailable. For example, Windows can use Consolas for Menlo or
Lucida Console for Monaco. The editor, placeholder and previews use the same
selected face.

**Caveat**, **Kalam**, **La Belle Aurore** and **Oooh Baby** come from
[Google Fonts](https://github.com/google/fonts/tree/main/ofl). Their TrueType files and
SIL Open Font Licenses are in `Sources/Inkrail/Resources`. The Mac app registers them
only for its own process. Windows and Linux load the same files from the packaged desk.
Handwriting keeps ligatures and contextual forms together by skipping the per-key
ribbon effects. Switching fonts preserves the saved ribbon settings. PDF and interactive
letters embed the selected handwriting face. RTF names the font, so the recipient
needs it installed to see the same handwriting.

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

The six built-in ambient sounds are 24-second stereo loops. Inkrail loads
one WAV on demand and plays it until you stop it or choose another sound.
Only the preset and volume are saved. They default to Rain and 25%, with
playback off at launch. Saved Night and Bonfire selections now open as
Quiet night and Fire respectively. The loops are separate from letter exports.
Run `python3 scripts/check-sounds.py` to check the WAVs and
`bash scripts/check-sounds-native.sh` after building the Mac app to verify
bundled audio decoding. Running
`python3 scripts/generate-ambience.py --output .build/ambience` renders
the five synthesized loops and copies the bundled Fire recording.

<details>
<summary>Recreate the Fire loop from the original recording</summary>

Save the [high-quality MP3](https://cdn.freesound.org/previews/508/508844_1934171-hq.mp3)
of [AugustSandberg’s CC0 cabin fireplace recording](https://freesound.org/people/AugustSandberg/sounds/508844/)
as `.build/ambience/fireplace.mp3`. The following FFmpeg command uses
seconds 14 through 38.5 of the recording and overlaps the ends by half a second.
The app ships the resulting WAV and needs no network access or FFmpeg.

```sh
ffmpeg -i .build/ambience/fireplace.mp3 -af '
  pan=stereo|c0=c0|c1=0.67*c1,highpass=f=59,equalizer=f=250:t=q:w=0.8:g=5,
  treble=f=3500:g=1,volume=22dB,alimiter=limit=0.235:level=0:attack=3:release=45:latency=1,
  aresample=22050,atrim=start=14:end=38.5,asetpts=PTS-STARTPTS,asplit[body][intro];
  [body]atrim=start=0.5,asetpts=PTS-STARTPTS,afade=t=out:st=23.5:d=0.5:curve=qsin[tail];
  [intro]atrim=end=0.5,afade=t=in:d=0.5:curve=qsin,adelay=23500:all=1[head];
  [tail][head]amix=inputs=2:normalize=0' \
  -ar 22050 -ac 2 -c:a pcm_s16le -fflags +bitexact -map_metadata -1 \
  .build/ambience/ambient-fire.wav
```

</details>

Saved Office and Crisp selections open as Royal and Vintage respectively.
On a fresh v0.1.2 install, the ivory paper uses **Classic** texture at **70%**
detail and **Maker’s mark** at **70%** relief, with **Margin style** set to
**None**. The slider is **Walnut** with a matching
**Brass** rail. **Classic** sounds start at **55%** volume. Turning on night
writing lights the lamp at **85%** intensity and **55%** warmth. The default
writing font is **Courier** on Mac and **Courier Prime** on Windows and Linux.

## Desk finishes and wider Focus Mode

Open **Make it yours (⌘,) → Desk** and choose **Leather study** for a warm
leather surface and paired bronze lamps, **Walnut study** for satin walnut
with the same lamps, or **Warm oak** for honey oak and two linen-shaded lamps.
The scene buttons change only the desk
finish and objects; your paper, embossing, roll, ink and lamp settings stay intact.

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

The default remains the original charcoal desk with no objects. These are
original procedural surfaces, locally rendered lamp artwork and small vector
objects, with no downloaded assets, random-on-redraw textures or animation
timers. Lamp bodies stay outside the paper; their light can reach its margins.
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
