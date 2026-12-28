# Windows and Linux native preview

These opt-in builds run the existing desk in WebView2 on Windows and WebKitGTK on Linux. The Win32 and GTK windows call the same Rust library through [inkrail_core.h](inkrail_core.h). The preview does not require a .NET runtime. Python stages the editor at build time. The normal ZIP, MSIX, Linux packages and macOS app still use their existing build paths.

**Use disposable writing only.** Each preview opens a separate `preview-profile` directory beside its executable. Rebuilding keeps this directory. Deleting the build directory also deletes the preview letters. Keep that folder private and out of any archives. The preview does not import installed profiles or follow custom library paths. Exporting to a location chosen in a file dialog can still replace a file there.

## Build and run

Run these commands from the repository root. Use Rust 1.87 or newer and Python 3.9 or newer. Both builds stage [the release editor and assets](../desk_payload.py) and verify their bytes.

### Windows

Use an x64 or ARM64 Visual Studio Developer PowerShell with C++ desktop tools, the Windows SDK, the corresponding MSVC Rust target and WebView2 Evergreen. The script downloads the same WebView2 SDK version as the current WinForms host. The optional smoke test runs in a disposable copy.

```powershell
./packaging/windows/native/build.ps1 -Smoke
./dist/native-windows/Inkrail.exe
```

### Linux

Use a C compiler, pkg-config, GTK 3 and WebKitGTK 4.1 development files. On Ubuntu 24.04, install `build-essential pkg-config libwebkit2gtk-4.1-dev gstreamer1.0-plugins-good`. The smoke test also uses `xvfb xauth dbus-x11 poppler-utils`.

```sh
bash packaging/linux/build-native.sh
dbus-run-session -- xvfb-run -a bash packaging/linux/tests/check-native.sh
./dist/native-linux/inkrail
```

## Compare with the current hosts

Run `cargo test --locked --manifest-path packaging/native/Cargo.toml` on Windows, Linux or macOS. These tests cover storage, damaged copies, interrupted transfers, retention, imports, export destinations, bridge messages and PDF state.

For the two-way compatibility test, install the .NET 10 SDK and build the native preview first. This test compiles the existing [Library.cs](../windows/host/Library.cs) and calls the Rust library through its actual C interface. Each implementation writes, edits and recovers the other's letters in temporary profiles.

```sh
python3 packaging/native/tests/compat/check.py dist/native-linux/libinkrail_core.so
```

```powershell
python packaging/native/tests/compat/check.py dist/native-windows/inkrail_core.dll
```

On macOS, `cargo build --release --locked --manifest-path packaging/native/Cargo.toml` builds the test library at `packaging/native/target/release/libinkrail_core.dylib`. The Swift app does not link it.

The [native preview workflow](../../.github/workflows/native-preview.yml) builds both implementations on each x64 runner, tests real editor input, native file transfers, both PDF modes and save on close, and compares the desk and Paper settings pixel by pixel. It uploads screenshots only. For local comparisons, build the [current packages](../../docs/DEVELOPMENT.md) from the same checkout. Use Node 24 on Windows, or `python3-gi gir1.2-gtk-3.0` and the smoke test tools on Linux.

```powershell
Expand-Archive dist/Inkrail-Windows-x64.zip -DestinationPath .build/reference
node packaging/windows/native/check-visual.mjs .build/reference/Inkrail-Windows-x64/Inkrail.exe
```

```sh
bash packaging/linux/tests/check-native-visual.sh dist/Inkrail-Linux-x64.tar.gz
```

## Before changing the release builds

The preview still needs library relocation and reconnection, installed profile upgrades, update checks, Store integration and distribution packaging. It deliberately reports unsupported operations to the desk. Keep production profiles separate until locking and upgrade behavior have passed the existing storage checks. Check the remaining flows in the [QA guide](../../qa/README.md) on x64 and ARM64, including real file pickers, keyboard and clipboard input, multi-page editing, protected exports, audio, animated desks, DPI scaling and Wayland. The two static pixel comparisons cover only the scenes they capture.
