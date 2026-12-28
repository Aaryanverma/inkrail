#!/usr/bin/env bash
# Run after build-native.sh in a desktop session or under xvfb-run and dbus-run-session.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
app=$here/../../../dist/native-linux
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
# Only copy code and assets. The test must never open the developer's profile.
cp "$app/inkrail" "$app/libinkrail_core.so" "$here/native-smoke.js" "$work/"
cp -R "$app/ui" "$work/"
timeout --kill-after=15s 90s "$work/inkrail" --smoke
profile=$work/preview-profile
for pdf in export.pdf export-text.pdf; do
    pdftotext "$profile/$pdf" "$work/$pdf.txt"
    grep -qF 'Imported on Linux.' "$work/$pdf.txt"
done
python3 - "$profile" <<'PY'
import json
from pathlib import Path
import sys

root = Path(sys.argv[1])
for ext in ("txt", "md", "rtf"):
    assert "Imported on Linux." in (root / f"export.{ext}").read_text(), ext
settings = json.loads((root / "preferences.json").read_bytes())
letter = root / "Library" / "Letters" / (settings["selectedID"] + ".json")
assert json.loads(letter.read_bytes())["text"] == "Saved on close!", letter
print("Verified GTK, the Rust library, native imports and exports, and the final save.")
PY
