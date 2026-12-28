#!/usr/bin/env bash
# Local Rust preview. The release packaging still uses build.sh.
set -euo pipefail
cd "$(dirname "$0")/../.."
if [[ $(uname -s) != Linux ]]; then
    echo 'Build the GTK preview on Linux.' >&2
    exit 1
fi
pkg-config --atleast-version=2.40 webkit2gtk-4.1
native=packaging/native
out=dist/native-linux
target=${CARGO_TARGET_DIR:-$native/target}
cargo build --manifest-path "$native/Cargo.toml" --release --locked --target-dir "$target"
python3 "$native/stage.py" "$out"
install -m755 "$target/release/libinkrail_core.so" "$out/"
# Link the existing GTK shell directly. Keep the Rust library beside the
# executable so the preview can run from any working directory.
cc -std=c11 -O2 -Wall -Wextra -Werror=implicit-function-declaration \
    packaging/linux/native/{preview,inkrail-gtk}.c -o "$out/inkrail" \
    -L"$out" -linkrail_core -Wl,-rpath,'$ORIGIN' \
    $(pkg-config --cflags --libs webkit2gtk-4.1 gtk+-3.0 gio-unix-2.0)
echo "Run $out/inkrail to use the isolated preview at $out/preview-profile."
