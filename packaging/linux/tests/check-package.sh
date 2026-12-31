#!/usr/bin/env bash
# Run in a Linux desktop session (use dbus-run-session and Xvfb for CI).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
if [[ ${1:-} == --installed ]]; then
    # The distribution harness places the test driver beside the installed binary.
    app=$(dirname "$(realpath "$(command -v inkrail)")")
    launcher=$app/inkrail
else
    archive=$(realpath "${1:?Pass the portable archive, AppImage or --installed}")
    if [[ $archive == *.AppImage ]]; then
        # Exercise the actual runtime without FUSE and keep test fixtures out of the release.
        (cd "$work" && "$archive" --appimage-extract >/dev/null)
        root=$work/squashfs-root
        app=$root/usr/bin
        launcher=$root/AppRun
        cmp "$root/inkrail.desktop" "$app/share/applications/inkrail.desktop"
        cmp "$root/inkrail.png" "$app/share/icons/hicolor/512x512/apps/inkrail.png"
        cmp "$root/.DirIcon" "$root/inkrail.png"
        test -s "$root/appimage-runtime.LICENSE"
    else
        tar -xzf "$archive" -C "$work"
        app=$work/$(basename "$archive" .tar.gz)
        launcher=$app/inkrail
    fi
    cp "$here/desk-smoke.js" "$app/linux-smoke.js"
    cp "${2:-$here/../../windows/tests/fixtures/oriented.heic}" "$app/ui/oriented.bin"
fi
(cd "$app" && sha256sum --quiet -c files.sha256)
timeout 120 "$launcher" --smoke --data "$work/profile"
proof=$work/profile/smoke
pdftotext "$proof/export.pdf" "$work/print.txt"
grep -Fq 'Inkrail on Linux' "$work/print.txt"
pdftotext "$proof/export-text.pdf" "$work/text-only.txt"
pdfimages -list "$proof/export-text.pdf" > "$work/text-only-images"
LC_ALL=C pdfinfo "$proof/export.pdf" > "$work/pdf-info"
pdftoppm -scale-to 480 -singlefile "$proof/export.pdf" "$work/paper"
/usr/bin/python3 - "$work" <<'PY'
from base64 import b64decode, urlsafe_b64decode
import gzip
from hashlib import pbkdf2_hmac
import json
import re
import sys
from pathlib import Path
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

work = Path(sys.argv[1])
profile = work / "profile"
proof = profile / "smoke"
settings = json.loads((profile / "preferences.json").read_bytes())
library = Path(settings["libraryLocation"])
assert library == proof / "library", settings
assert settings["preferences"]["nightMode"] is True, settings
for key, expected in (("paper", "cream"), ("marginStyle", "botanical"), ("paperEmbossing", "sunburst"),
                      ("mechanismStyle", "classic"), ("deskFinish", "walnut"), ("deskAccent", "envelope")):
    assert settings["preferences"][key] == expected, (key, settings)
letter = json.loads((library / "Letters" / (settings["selectedID"] + ".json")).read_bytes())
assert letter["text"] == "Inkrail on Linux\f\fAnother sheet!", letter
assert letter["formatting"] and letter["seal"]["text"] == "Linux desk", letter
for ext in ("txt", "md", "html"):
    content = (proof / f"export.{ext}").read_text()
    assert content.index("Inkrail on Linux") < content.index("Another sheet"), ext
rtf = (proof / "export.rtf").read_text(encoding="ascii")
assert rtf.startswith(r"{\rtf1") and re.search(r"\\b\b", rtf), "Missing rich text or bold formatting"
assert rtf.index("Inkrail on Linux") < rtf.index("Another sheet") and "Linux desk" not in rtf, "Incorrect RTF letter body"
for path in ("print.txt", "text-only.txt"):
    pages = [page.strip() for page in (work / path).read_text().split("\f")]
    assert pages[:2] == ["Inkrail on Linux", ""] and pages[2].startswith("Another sheet"), pages
    if path == "text-only.txt":
        assert pages[2:] == ["Another sheet", ""], "Unexpected text-only PDF contents"
assert not re.search(r"^\s*\d+", (work / "text-only-images").read_text(), re.M), "Text-only PDF includes images"
protected = (proof / "export-protected.html").read_text()
assert "Inkrail on Linux" not in protected
encrypted = json.loads(re.search(r'<script type="application/json" id="encrypted-letter">(.*?)</script>', protected).group(1))
key = pbkdf2_hmac("sha256", b"Inkrail test password", b64decode(encrypted["salt"]), 600000, 32)
clear = AESGCM(key).decrypt(b64decode(encrypted["iv"]), b64decode(encrypted["ciphertext"]), None)
assert clear == (proof / "export.html").read_bytes(), "Protected and unprotected letters differ"
payload = (proof / "export.inkrail").read_text(encoding="ascii")
assert re.fullmatch(r"inkrail:v1\.[A-Za-z0-9_-]+", payload)
card = (proof / "export.png").read_bytes()
assert card.startswith(b"\x89PNG\r\n\x1a\n") and b"tEXtInkrail\0" + payload.encode("ascii") in card, "QR card lost the letter"
data = json.loads(gzip.decompress(urlsafe_b64decode(payload.split(".")[1] + "==")))
assert data["settings"]["seal"]["text"] == "Linux desk" and data["effect"] == "snow"
assert "Desk test" in data["body"] and "data:image/jpeg;base64," in data["body"]
assert re.search(rb'<html\b[^>]*\bdata-effect="poppers"', clear), "Missing selected letter effect"
info = (work / "pdf-info").read_text()
assert re.search(r"^Pages:\s+3$", info, re.M) and re.search(r"^Page size:\s+540 x 699 pts", info, re.M), info
with (work / "paper.ppm").open("rb") as image:
    assert image.readline().strip() == b"P6"
    width, height = map(int, image.readline().split())
    assert image.readline().strip() == b"255"
    pixels = image.read()
assert len(pixels) == width * height * 3
# Sample the middle of the sheet, away from the letter and decorative margins.
# This catches solid-black GPU print output and missing (plain white) stationery.
paper = [pixels[(y*width+x)*3:(y*width+x)*3+3]
         for y in range(height//3, height*2//3, 3) for x in range(width//3, width*2//3, 3)]
assert sum(r > 150 and r-g > 3 and g-b > 8 for r,g,b in paper) > len(paper)*0.9, "Missing cream paper"
assert len(set(paper)) > 20, "Missing paper texture"
print("Verified Linux editor, save on close, stationery, and interactive exports.")
PY
