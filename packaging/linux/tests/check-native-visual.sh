#!/usr/bin/env bash
# Compare both hosts on a single private X display. Never capture the user's desktop.
# Pass a matching managed .tar.gz or a directory with inkrail, libinkrail-gtk.so and ui/.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
managed=$(realpath "${1:?Pass the Linux release archive or managed app directory}")
cd "$here/../../.."
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
mkdir -p "$work/native" "$work/managed" .build/native-visual
if [[ -d $managed ]]; then
    cp "$managed"/{inkrail,*.so,*.dll,*.json} "$work/managed/"
    cp -R "$managed/ui" "$work/managed/"
else
    tar -xzf "$managed" --strip-components=1 -C "$work/managed"
fi
cp -R dist/native-linux/{inkrail,libinkrail_core.so,ui} "$work/native/"
cp "$here/native-visual.js" "$work/managed/linux-smoke.js"
# The managed driver wraps its fixture in an async function and closes the
# window when it returns. The native driver evaluates the script directly.
{
    echo 'void (async () => {'
    cat "$here/native-visual.js"
    echo '})().catch(e => console.error(String(e.stack || e))).finally(async () => {'
    echo 'const {call} = await import(new URL("bridge.js", document.baseURI).href);'
    echo 'await call("windowAction", "close"); });'
} > "$work/native/native-smoke.js"

export GDK_BACKEND=x11 GDK_SCALE=1 TZ=UTC
dbus-run-session -- xvfb-run -a -s '-screen 0 1280x1024x24' /usr/bin/python3 - "$work" <<'PY'
import os
import subprocess
import sys
import time
from pathlib import Path

import gi
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk

work = Path(sys.argv[1])
out = Path(".build/native-visual")
display = Gdk.Display.open(os.environ["DISPLAY"])
root = display.get_default_screen().get_root_window()


def capture(app, marker, scene):
    deadline = time.monotonic() + 30
    previous = None
    while time.monotonic() < deadline:
        if app.poll() is not None:
            raise RuntimeError(f"The app exited before capturing {scene}")
        time.sleep(.15)
        if not marker.exists():
            continue
        frame = Gdk.pixbuf_get_from_window(root, 0, 0, root.get_width(), root.get_height())
        pixels = frame.get_pixels()
        if previous == pixels and len(set(pixels)) > 64:
            return frame
        previous = pixels
    raise RuntimeError(f"Timed out waiting for a stable {scene}")


def run(name):
    folder = work / name
    command = [folder / "inkrail", "--smoke"]
    if name == "managed":
        command.extend(["--data", work / "profile"])
        proof = work / "profile/smoke"
    else:
        proof = folder / "preview-profile"
    app = subprocess.Popen(command)
    frames = {}
    try:
        for scene, marker in [("desk", "export.txt"), ("paper", "export.md")]:
            frame = capture(app, proof / marker, scene)
            frame.savev(str(out / f"{name}-{scene}.png"), "png", [], [])
            frames[scene] = frame.get_pixels()
            # Acknowledge each capture via the smoke driver's native import path.
            ack = proof / "captured.tmp"
            ack.write_text(scene)
            ack.replace(proof / "import.md")
        if app.wait(timeout=20):
            raise RuntimeError(f"{name} failed during close")
    finally:
        if app.poll() is None:
            app.kill()
            app.wait()
    if frames["desk"] == frames["paper"]:
        raise RuntimeError(f"{name} did not display the settings panel")
    return frames


baseline = run("managed")
preview = run("native")
for scene in baseline:
    if baseline[scene] != preview[scene]:
        raise AssertionError(f"{scene} pixels differ. Compare the captures in {out}.")
print(f"Verified identical GTK desk and paper settings pixels. Captures in {out}.")
PY
