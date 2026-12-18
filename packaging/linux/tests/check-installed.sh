#!/usr/bin/env bash
# Type through X11 or a nested Wayland compositor and reopen the installed desk.
set -euo pipefail
wayland=false
if [[ ${1:-} == --wayland ]]; then wayland=true; shift; fi
work=$(mktemp -d)
# A caller can retain the fresh data directory to verify an upgrade or uninstall.
export XDG_DATA_HOME=${1:-$work/data}
mkdir "$XDG_DATA_HOME"
export XDG_CONFIG_HOME=$work/config
if $wayland; then
    export XDG_RUNTIME_DIR=$work/runtime WAYLAND_DISPLAY=inkrail-keys
    mkdir -m 700 "$XDG_RUNTIME_DIR"
    weston --backend=x11 --renderer=pixman --shell=kiosk-shell.so --width=1080 --height=760 \
        --socket="$WAYLAND_DISPLAY" --idle-time=0 --log="$work/weston.log" &
else
    openbox >/dev/null 2>&1 &
fi
wm=$!
app=
cleanup() {
    if [[ -n $app ]]; then kill "$app" 2>/dev/null || true; fi
    kill "$wm" 2>/dev/null || true
    rm -rf -- "$work"
}
trap cleanup EXIT
if $wayland; then
    # XTest targets Weston's X11 window. Weston delivers real wl_keyboard events to GTK.
    compositor_window=
    for ((i=0; i<100; i++)); do
        for candidate in $(xdotool search --onlyvisible --name '.*' || true); do
            if [[ $(xdotool getwindowname "$candidate" 2>/dev/null) == "Weston Compositor"* ]]; then
                compositor_window=$candidate
                break
            fi
        done
        [[ -n $compositor_window && -S $XDG_RUNTIME_DIR/$WAYLAND_DISPLAY ]] && break
        sleep .1
    done
    [[ -n $compositor_window && -S $XDG_RUNTIME_DIR/$WAYLAND_DISPLAY ]] || { cat "$work/weston.log"; exit 1; }
    export GDK_BACKEND=wayland
    xdotool mousemove --window "$compositor_window" 525 350 windowfocus --sync "$compositor_window"
else
    # Wait for the window manager so Alt+F4 delivers a normal WM_DELETE_WINDOW.
    for ((i=0; i<80; i++)); do
        if wmctrl -m 2>/dev/null | grep -qi openbox; then break; fi
        sleep .1
    done
fi
open_desk() {
    inkrail &
    app=$!
    if $wayland; then return; fi
    # GTK also maps transient X windows. Select the managed application window.
    win=
    for ((i=0; i<300; i++)); do
        win=$({ wmctrl -lp 2>/dev/null || true; } | awk -v pid="$app" '$3 == pid && $NF == "Inkrail" {print $1; exit}')
        if [[ -n $win ]]; then break; fi
        sleep .1
    done
    [[ -n $win ]] || { echo "Inkrail did not map its main window" >&2; return 1; }
    xdotool windowactivate --sync "$win"
}
close_desk() {
    if $wayland; then
        # The kiosk shell has no title bar. Session termination uses the same save handshake.
        kill -TERM "$app"
    else
        xdotool key --clearmodifiers alt+F4
    fi
    for ((i=0; i<300; i++)); do
        if ! kill -0 "$app" 2>/dev/null; then wait "$app"; app=; return; fi
        sleep .1
    done
    echo "Inkrail did not finish saving and closing" >&2; return 1
}
letters=$XDG_DATA_HOME/Inkrail/Library/Letters
open_desk
# A mapped WebKit window can precede editor startup. Confirm the focused desk
# accepts real input before issuing the uninterrupted new/type/close burst.
for ((i=0; i<30; i++)); do
    xdotool type --clearmodifiers '~'
    sleep 1
    if grep -Fql '~' "$letters"/*.json 2>/dev/null; then break; fi
done
grep -Fql '~' "$letters"/*.json
second=0
timeout 5 inkrail || second=$?
[[ $second == 1 ]] || { echo "Unexpected second-launch exit status: $second" >&2; exit 1; }
if ! $wayland; then
    wait_fullscreen() {
        local expected=$1 state
        for ((i=0; i<50; i++)); do
            state=$(xprop -id "$win" _NET_WM_STATE)
            if [[ $expected == on && $state == *_NET_WM_STATE_FULLSCREEN* ]] ||
               [[ $expected == off && $state != *_NET_WM_STATE_FULLSCREEN* ]]; then return; fi
            sleep .1
        done
        echo "Expected full screen $expected, got $state" >&2
        return 1
    }
    # The file menu starts on New. Wrap past About and Updates to reach Full screen.
    xdotool key --clearmodifiers alt+f Up Up Up Return
    wait_fullscreen on
    xdotool key --clearmodifiers F11
    wait_fullscreen off
fi
xdotool key --clearmodifiers ctrl+n
xdotool type --clearmodifiers 'Erase this draft'
xdotool key --clearmodifiers ctrl+a BackSpace BackSpace Delete
xdotool type --clearmodifiers --delay 9 "A Linux letter"
xdotool key --clearmodifiers ctrl+Home BackSpace ctrl+End Delete
close_desk
python3 - "$letters" <<'PY'
import json
import sys
from pathlib import Path

assert any(json.loads(path.read_bytes())["text"] == "A Linux letter"
           for path in Path(sys.argv[1]).glob("*.json")), "Could not clear and retype the letter"
PY
open_desk
# A restored letter on disk alone cannot tell us whether the editor restored it.
for ((i=0; i<30; i++)); do
    xdotool key --clearmodifiers ctrl+End
    xdotool type --clearmodifiers '!'
    sleep 1
    if grep -Fql 'A Linux letter!' "$letters"/*.json; then break; fi
done
grep -Fql 'A Linux letter!' "$letters"/*.json
xdotool type --clearmodifiers --delay 9 ' again'
close_desk
grep -Elq 'A Linux letter!+ again' "$letters"/*.json
echo "Verified installed app, real typing, profile lock, save on close and reopen."
