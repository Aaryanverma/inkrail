#!/usr/bin/env bash
# Run the release payload under each supported distribution's own WebKitGTK.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)

if [[ ${1:-} != --inside ]]; then
    if [[ $# -lt 2 || $# -gt 3 ]]; then
        echo "Usage: bash $0 debian|fedora x64|arm64 [dist-directory]" >&2
        exit 2
    fi
    # shellcheck source=../container-common.sh
    source "$here/../container-common.sh"
    distro=$1 arch=$2 dist=${3:-$here/../../../dist}
    platform=$(inkrail_container_platform "$arch")
    engine=$(inkrail_container_engine)
    case "$distro" in
        debian) image=docker.io/library/debian:13; formats=(tar.gz deb) ;;
        fedora) image=docker.io/library/fedora:44; formats=(rpm AppImage) ;;
        *) echo "Expected debian or fedora, got: $distro" >&2; exit 2 ;;
    esac
    container=$("$engine" create --platform "$platform" --shm-size=512m \
        "$image" bash /tmp/check-distro.sh --inside "$distro" "$arch")
    trap '"$engine" rm -f "$container" >/dev/null' EXIT
    for script in check-distro.sh check-package.sh check-installed.sh desk-smoke.js; do
        "$engine" cp "$here/$script" "$container:/tmp/$script"
    done
    "$engine" cp "$here/../../windows/tests/fixtures/oriented.heic" "$container:/tmp/oriented.heic"
    for format in "${formats[@]}"; do
        package=Inkrail-Linux-$arch.$format
        "$engine" cp "$dist/$package" "$container:/tmp/$package"
    done
    "$engine" start -a "$container"
    # Podman and Docker versions vary in how start --attach reports exit status.
    exit "$("$engine" inspect --format '{{.State.ExitCode}}' "$container")"
fi

distro=$2 arch=$3
package=/tmp/Inkrail-Linux-$arch
case "$distro" in
    debian)
        export DEBIAN_FRONTEND=noninteractive
        apt-get update
        apt-get install -y --no-install-recommends "$package.deb"
        apt-get install -y --no-install-recommends xvfb dbus-daemon poppler-utils \
            python3-cryptography openbox xdotool wmctrl x11-utils fonts-dejavu-core passwd util-linux
        ;;
    fedora)
        dnf -y install "$package.rpm"
        rpm -V inkrail
        dnf -y install xorg-x11-server-Xvfb dbus-daemon poppler-utils python3-cryptography \
            openbox xdotool wmctrl xprop dejavu-sans-fonts shadow-utils util-linux diffutils
        ;;
esac
(cd /opt/inkrail && sha256sum --quiet -c files.sha256)
ldd -r /opt/inkrail/libinkrail-gtk.so > /tmp/linked
if grep -E 'not found|undefined symbol' /tmp/linked; then exit 1; fi
install -m 644 "$here/desk-smoke.js" /opt/inkrail/linux-smoke.js
install -m 644 "$here/oriented.heic" /opt/inkrail/ui/oriented.bin
useradd -m desk-test
install -d -m 1777 /tmp/.X11-unix /tmp/.ICE-unix
install -d -m 700 -o desk-test /tmp/inkrail-runtime
runuser -u desk-test -- env HOME=/home/desk-test XDG_RUNTIME_DIR=/tmp/inkrail-runtime \
    GDK_BACKEND=x11 DISPLAY=:99 dbus-run-session -- bash -euo pipefail -c '
        Xvfb "$DISPLAY" -screen 0 1280x1024x24 -nolisten tcp &
        server=$!
        trap "kill $server" EXIT
        for ((i=0; i<100; i++)); do
            if xprop -root >/dev/null 2>&1; then break; fi
            sleep .1
        done
        xprop -root >/dev/null
        if [[ $1 == debian ]]; then
            bash /tmp/check-package.sh "$2.tar.gz" /tmp/oriented.heic
        else
            bash /tmp/check-package.sh "$2.AppImage" /tmp/oriented.heic
        fi
        bash /tmp/check-package.sh --installed
        bash /tmp/check-installed.sh "$HOME/saved-data"
        cd "$HOME/saved-data"
        find Inkrail -type f -exec sha256sum {} + > "$HOME/letters.sha256"
    ' bash "$distro" "$package"
rm /opt/inkrail/linux-smoke.js /opt/inkrail/ui/oriented.bin
case "$distro" in
    debian) apt-get purge -y inkrail ;;
    fedora) dnf -y remove inkrail ;;
esac
runuser -u desk-test -- bash -ec 'cd "$HOME/saved-data" && sha256sum --quiet -c "$HOME/letters.sha256"'
