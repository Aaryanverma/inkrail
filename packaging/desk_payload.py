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


def desk_files():
    windows = PACKAGING / "windows"
    for folder in ("ui", "notices"):
        for path in sorted((windows / folder).rglob("*")):
            relative = path.relative_to(windows)
            if path.is_file() and not any(part.startswith(".") for part in relative.parts):
                yield relative.as_posix(), path
    for path in sorted(RESOURCES.iterdir()):
        if not path.name.startswith(".") and path.suffix in {".png", ".wav", ".mp3", ".ttf"} and path.is_file():
            yield "ui/assets/" + path.name, path
    for path in sorted(RESOURCES.glob("*-OFL.txt")):
        yield "notices/" + path.name, path
    for name in ("InteractiveLetter.html", "ProtectedInteractiveLetter.html"):
        yield "ui/assets/" + name, RESOURCES / name
    yield "notices/Sound-Credits.txt", RESOURCES / "Sound-Credits.txt"
    yield "LICENSE.txt", PACKAGING.parent / "LICENSE"


if __name__ == "__main__":
    print(version_bytes().decode("ascii"), end="")
