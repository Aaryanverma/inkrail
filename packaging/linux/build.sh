#!/usr/bin/env bash
# Build on the target Linux architecture. The .NET runtime travels with the app.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
if [[ $# -gt 0 ]]; then exec bash "$here/build-container.sh" "$@"; fi
root=$(cd "$here/../.." && pwd)
cd "$root"
case "$(uname -s)-$(uname -m)" in
    Linux-x86_64) arch=x64; deb_arch=amd64 ;;
    Linux-aarch64) arch=arm64; deb_arch=arm64 ;;
    *) echo "Build on x86-64 or ARM64 Linux." >&2; exit 1 ;;
esac

version=${INKRAIL_VERSION:-$(git describe --tags --abbrev=0 2>/dev/null || echo v0.0.0)}
version=${version#v}
[[ $version =~ ^[0-9]+([.][0-9]+)*([-~][a-zA-Z0-9.]+)?$ ]] || { echo "Invalid package version: $version" >&2; exit 2; }
# Both Debian and RPM use ~ to order prereleases before the final release.
version=${version/-/'~'}
export INKRAIL_VERSION="$version"
pkg-config --atleast-version=2.40 webkit2gtk-4.1
mkdir -p .build dist
work=$(mktemp -d "$root/.build/linux.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
name=Inkrail-Linux-$arch
bundle=$work/$name
out=$work/output
mkdir -p "$out" "$bundle"

if [[ -n ${INKRAIL_PUBLISHED_HOST:-} ]]; then
    cp -a -- "$INKRAIL_PUBLISHED_HOST/." "$bundle/"
else
    bash "$here/publish-host.sh" "$arch" "$bundle"
fi
# pkg-config returns separate compiler and linker arguments.
cc -std=c11 -O2 -Wall -Wextra -Werror=implicit-function-declaration -fPIC -shared \
    "$here/native/inkrail-gtk.c" -o "$bundle/libinkrail-gtk.so" \
    $(pkg-config --cflags --libs webkit2gtk-4.1 gtk+-3.0 gio-unix-2.0)
python3 "$here/package.py" --arch "$arch" --stage "$bundle"
tar -czf "$out/$name.tar.gz" --owner=0 --group=0 --sort=name -C "$work" "$name"
python3 "$here/package.py" --arch "$arch" --verify "$out/$name.tar.gz"

deb=$work/deb
install -d "$deb/DEBIAN" "$deb/opt" "$deb/usr/bin"
cp -al "$bundle" "$deb/opt/inkrail"
ln -s /opt/inkrail/inkrail "$deb/usr/bin/inkrail"
install -Dm644 "$here/inkrail.desktop" "$deb/usr/share/applications/inkrail.desktop"
install -Dm644 "$root/docs/assets/inkrail-app-icon.png" "$deb/usr/share/icons/hicolor/512x512/apps/inkrail.png"
cat > "$deb/DEBIAN/control" <<CONTROL
Package: inkrail
Version: $version
Architecture: $deb_arch
Section: editors
Priority: optional
Maintainer: Inkrail contributors <noreply@github.com>
Depends: libc6 (>= 2.39), libgtk-3-0t64, libwebkit2gtk-4.1-0 (>= 2.40), gstreamer1.0-plugins-good, libstdc++6, zlib1g, libssl3t64
Homepage: https://github.com/Aaryanverma/inkrail
Description: Offline typewriter desk for writing and sealing letters
CONTROL
dpkg-deb --root-owner-group --build "$deb" "$out/$name.deb"

rpmroot=$work/rpm
mkdir -p "$rpmroot"/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS}
ln "$out/$name.tar.gz" "$rpmroot/SOURCES/"
cp "$here/inkrail.desktop" "$rpmroot/SOURCES/"
cp docs/assets/inkrail-app-icon.png "$rpmroot/SOURCES/"
rpmbuild -bb --define "_topdir $rpmroot" --define "inkrail_version $version" \
    --define "inkrail_arch $arch" "$here/inkrail.spec"
mv "$rpmroot"/RPMS/*/*.rpm "$out/$name.rpm"
mv "$out"/* dist/
