"""Files that must reach both hosts of the web editor, at identical paths."""

import os
from pathlib import Path
import plistlib
import re

PACKAGING = Path(__file__).resolve().parent
RESOURCES = PACKAGING.parent / "Sources/Inkrail/Resources"


def version_bytes():
    """Stamp the release tag, falling back to the Mac app version for local builds."""
    tag = os.environ.get("INKRAIL_VERSION")
    if not tag and os.environ.get("GITHUB_REF_TYPE") == "tag":
        tag = os.environ["GITHUB_REF_NAME"]
    if not tag:
        tag = plistlib.loads((PACKAGING / "Info.plist").read_bytes())["CFBundleShortVersionString"]
    version = tag.removeprefix("v").replace("~", "-")
    if not re.fullmatch(r"(?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){2}(?:-[a-zA-Z0-9]+(?:\.[a-zA-Z0-9]+)*)?", version):
        raise ValueError(f"Invalid Inkrail release version: {tag}")
    return (version + "\n").encode("ascii")


def check_desk_fonts(files):
    """Catch a missing face or license even when a recursive copy omits it from the manifest."""
    four_styles = ("-Regular", "-Bold", "-Italic", "-BoldItalic")
    families = {
        "CourierPrime": four_styles, "Cousine": four_styles, "IBMPlexMono": four_styles,
        "RobotoSerif": ("", "-Italic"), "Gelasio": ("", "-Italic"), "Inconsolata": ("",),
        "Caveat": ("",), "Kalam": ("-Regular",), "LaBelleAurore": ("",), "OoohBaby": ("-Regular",),
        "CinzelDecorative": ("-Bold",),
    }
    for family, styles in families.items():
        license_name = f"{family}-OFL.txt"
        for folder in ("notices", "ui/assets"):
            name = f"{folder}/{license_name}"
            if name not in files or b"SIL OPEN FONT LICENSE" not in files[name].read_bytes().upper():
                raise ValueError(f"Missing or invalid font license: {name}")
        for style in styles:
            # The web editor and offline letters share one copy of each face.
            name = f"ui/assets/{family}{style}.woff2"
            if name not in files:
                raise ValueError(f"Missing font: {name}")
            with files[name].open("rb") as font:
                if font.read(4) != b"wOF2":
                    raise ValueError(f"Invalid font: {name}")


def desk_files():
    entries = list(_desk_files())
    files = dict(entries)
    check_desk_fonts(files)
    for name in ("libheif.js", "LICENSE.txt", "NOTICE.txt"):
        decoder_file = files.get("ui/vendor/libheif/" + name)
        if not decoder_file or not decoder_file.stat().st_size:
            raise ValueError(f"Missing HEIC decoder file: {name}")
    for name in ("qr-card.js", "qr-data.js", "vendor/uqr/uqr.js", "vendor/uqr/LICENSE.txt"):
        resource = files.get("ui/" + name)
        if not resource or not resource.stat().st_size:
            raise ValueError(f"Missing QR card resource: {name}")
    artwork = {"paper-grain.png", "paper-grain.webp", "maker-mark.png", "letter-seal-wax.png",
               "ReaderCard-direct.png", "ReaderCard-file.png"}
    for shape in ("round", "oval", "scalloped"):
        for color in ("oxblood", "forest", "navy", "plum"):
            artwork.add(f"letter-seal-{shape}-{color}.png")
    missing = sorted(name for name in artwork if "ui/assets/" + name not in files)
    if missing:
        raise ValueError(f"Missing desk or letter artwork: {', '.join(missing)}")
    yield from entries


def _desk_files():
    windows = PACKAGING / "windows"
    for path in sorted((windows / "ui").rglob("*")):
        relative = path.relative_to(windows)
        if path.is_file() and not any(part.startswith(".") for part in relative.parts):
            yield relative.as_posix(), path
    extensions = {".png", ".wav", ".mp3", ".woff2", ".bin", ".json", ".webp"}
    for path in sorted(RESOURCES.iterdir()):
        if not path.name.startswith(".") and path.suffix in extensions and path.is_file():
            yield "ui/assets/" + path.name, path
    for path in sorted(RESOURCES.glob("*-OFL.txt")):
        yield "notices/" + path.name, path
        # The offline exporter can fetch only files under ui/.
        yield "ui/assets/" + path.name, path
    for name in ("InteractiveLetter.html", "ProtectedInteractiveLetter.html"):
        yield "ui/assets/" + name, RESOURCES / name
    for path in sorted(RESOURCES.glob("LetterEffect-*.html")):
        yield "ui/assets/" + path.name, path
    yield "notices/Sound-Credits.txt", RESOURCES / "Sound-Credits.txt"
    yield "LICENSE.txt", PACKAGING.parent / "LICENSE"


if __name__ == "__main__":
    print(version_bytes().decode("ascii"), end="")
