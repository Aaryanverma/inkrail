#!/usr/bin/env bash
# Wrap the verified portable bundle in a type 2 AppImage without mounting it.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
arch=${1:?Pass x64 or arm64}
bundle=${2:?Pass the staged Linux bundle}
output=${3:?Pass the output AppImage path}
release=20251108
case "$arch" in
    x64)
        cpu=x86_64
        digest=2fca8b443c92510f1483a883f60061ad09b46b978b2631c807cd873a47ec260d ;;
    arm64)
        cpu=aarch64
        digest=00cbdfcf917cc6c0ff6d3347d59e0ca1f7f45a6df1a428a0d6d8a78664d87444 ;;
    *) echo "Expected x64 or arm64, got: $arch" >&2; exit 2 ;;
esac

work=$(mktemp -d "$(dirname "$bundle")/appimage.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
runtime=${INKRAIL_APPIMAGE_RUNTIME:-}
if [[ -z $runtime ]]; then
    runtime=$work/runtime-$cpu
    curl --fail --silent --show-error --location --retry 3 --proto '=https' \
        "https://github.com/AppImage/type2-runtime/releases/download/$release/runtime-$cpu" -o "$runtime"
fi
printf '%s  %s\n' "$digest" "$runtime" | sha256sum -c -

# Keep .NET, the native bridge and ui/ together. Relative links work at any mount point.
appdir=$work/Inkrail.AppDir
mkdir -p "$appdir/usr"
cp -al "$bundle" "$appdir/usr/bin"
ln -s usr/bin/inkrail "$appdir/AppRun"
cp "$bundle/share/applications/inkrail.desktop" "$appdir/"
cp "$bundle/share/icons/hicolor/512x512/apps/inkrail.png" "$appdir/"
ln -s inkrail.png "$appdir/.DirIcon"
cp "$here/appimage-runtime.LICENSE" "$appdir/"

# The upstream runtime looks for SquashFS immediately after its ELF sections.
mksquashfs "$appdir" "$work/image.squashfs" -noappend -all-root -no-xattrs -comp zstd -no-progress
cat "$runtime" "$work/image.squashfs" > "$work/Inkrail.AppImage"
chmod 755 "$work/Inkrail.AppImage"
mv "$work/Inkrail.AppImage" "$output"
