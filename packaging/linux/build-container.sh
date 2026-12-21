#!/usr/bin/env bash
# Package for a chosen Linux CPU using a native or emulated Ubuntu builder.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
# shellcheck source=container-common.sh
source "$here/container-common.sh"

case "${1:-}" in
    x64|arm64) arches=("$1"); shift ;;
    all) arches=(x64 arm64); shift ;;
    ''|--smoke)
        case "$(uname -m)" in
            x86_64|amd64) arches=(x64) ;;
            aarch64|arm64) arches=(arm64) ;;
            *) echo "Pass the target CPU: x64, arm64 or all." >&2; exit 2 ;;
        esac ;;
    *) echo "Usage: bash $0 [x64|arm64|all] [--smoke]" >&2; exit 2 ;;
esac
smoke=false
if [[ ${1:-} == --smoke ]]; then smoke=true; shift; fi
if [[ $# -ne 0 ]]; then echo "Usage: bash $0 [x64|arm64|all] [--smoke]" >&2; exit 2; fi

engine=$(inkrail_container_engine)
export CONTAINER_ENGINE=$engine
build=("$engine" build)
if [[ ${engine##*/} == docker ]]; then
    if "$engine" buildx version >/dev/null 2>&1; then
        build=("$engine" buildx build --load)
    else
        # Docker's legacy builder accepts --platform but builds for the daemon
        # CPU. Catch that before it downloads the SDK or labels the wrong image.
        daemon_arch=$("$engine" version --format '{{.Server.Arch}}')
        for arch in "${arches[@]}"; do
            if [[ $(inkrail_container_platform "$arch") != "linux/$daemon_arch" ]]; then
                echo "Install the Docker Buildx plugin for cross-architecture builds, or use Podman." >&2
                exit 1
            fi
        done
        build+=(--build-arg "BUILDPLATFORM=linux/$daemon_arch")
    fi
elif [[ ${engine##*/} == podman ]]; then
    build+=(--build-arg "BUILDPLATFORM=linux/$("$engine" info --format '{{.Host.Arch}}')")
fi
version=${INKRAIL_VERSION:-}
if [[ -z $version && ${GITHUB_REF_TYPE:-} == tag ]]; then version=$GITHUB_REF_NAME; fi
work=$(mktemp -d)
container=
cleanup() {
    if [[ -n $container ]]; then "$engine" rm -f "$container" >/dev/null; fi
    rm -rf -- "$work"
}
trap cleanup EXIT
mkdir "$work/context" "$work/output"
# Include local edits, and keep unrelated files and host-specific build output out of the image.
COPYFILE_DISABLE=1 tar -C "$root" --exclude=bin --exclude=obj --exclude=__pycache__ \
    --exclude=.DS_Store -cf - \
    LICENSE docs/assets/inkrail-app-icon.png Sources/Inkrail/Resources \
    packaging/Info.plist packaging/Directory.Build.props packaging/desk_payload.py \
    packaging/linux packaging/windows/ui packaging/windows/notices \
    packaging/windows/host | tar -xf - -C "$work/context"
for arch in "${arches[@]}"; do
    platform=$(inkrail_container_platform "$arch")
    "${build[@]}" --platform "$platform" --build-arg "INKRAIL_ARCH=$arch" \
        --build-arg "INKRAIL_VERSION=$version" --iidfile "$work/image-$arch.id" \
        -f "$work/context/packaging/linux/Containerfile" "$work/context"
    # Extract the files from the final scratch stage without running the target CPU.
    container=$("$engine" create --platform "$platform" "$(cat "$work/image-$arch.id")" /unused)
    "$engine" cp "$container:/dist/." "$work/output"
    "$engine" rm "$container" >/dev/null
    container=
    if $smoke; then
        for distro in debian fedora; do
            bash "$here/tests/check-distro.sh" "$distro" "$arch" "$work/output"
        done
    fi
done
mkdir -p "$root/dist"
mv "$work/output/"* "$root/dist/"
