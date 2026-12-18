"""Assemble or verify the Linux release archive for the requested architecture."""

import argparse
import hashlib
import os
from pathlib import Path, PurePosixPath
import shutil
import sys
import tarfile

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from desk_payload import desk_files, version_bytes

MACHINE = {"x64": 62, "arm64": 183}
RUNTIME_NOTICES = ("notices/DotNet/LICENSE.TXT", "notices/DotNet/THIRD-PARTY-NOTICES.TXT")
PORTABLE_FILES = {
    "install.sh": HERE / "install.sh",
    "share/applications/inkrail.desktop": HERE / "inkrail.desktop",
    "share/icons/hicolor/512x512/apps/inkrail.png": HERE.parents[1] / "docs/assets/inkrail-app-icon.png",
}


def digest(stream):
    result = hashlib.sha256()
    while chunk := stream.read(1024 * 1024):
        result.update(chunk)
    return result.hexdigest()


def verify(archive, arch):
    prefix = f"Inkrail-Linux-{arch}"
    hashes = {}
    manifest = {}
    with tarfile.open(archive, "r|gz") as tar:
        for item in tar:
            name = PurePosixPath(item.name)
            if name.parts[:1] != (prefix,) or ".." in name.parts:
                raise ValueError(f"Unexpected archive path: {item.name}")
            if item.isdir():
                continue
            name = name.relative_to(prefix).as_posix()
            if not item.isfile() or name in hashes or name == "files.sha256" and manifest:
                raise ValueError(f"Invalid or duplicate archive entry: {name}")
            stream = tar.extractfile(item)
            if name == "files.sha256":
                for line in stream.read().decode().splitlines():
                    checksum, filename = line.split("  ", 1)
                    if filename in manifest:
                        raise ValueError(f"Duplicate manifest entry: {filename}")
                    manifest[filename] = checksum
            elif name in ("inkrail", "libinkrail-gtk.so"):
                head = stream.read(20)
                if (head[:6] != b"\x7fELF\x02\x01" or int.from_bytes(head[18:20], "little") != MACHINE[arch]
                        or name == "inkrail" and not item.mode & 0o111):
                    raise ValueError(f"Wrong ELF architecture or permissions: {name}")
                h = hashlib.sha256(head)
                while chunk := stream.read(1024 * 1024):
                    h.update(chunk)
                hashes[name] = h.hexdigest()
            else:
                if name == "install.sh" and not item.mode & 0o111:
                    raise ValueError("The portable installer must be executable")
                hashes[name] = digest(stream)
    if hashes != manifest:
        raise ValueError("File checksums differ from files.sha256")
    for name in ("inkrail", "libinkrail-gtk.so", "START-HERE.txt", "version.txt", *RUNTIME_NOTICES):
        if not hashes.get(name) or hashes[name] == hashlib.sha256(b"").hexdigest():
            raise ValueError(f"Missing package file: {name}")
    if os.environ.get("INKRAIL_VERSION") or os.environ.get("GITHUB_REF_TYPE") == "tag":
        if hashes["version.txt"] != hashlib.sha256(version_bytes()).hexdigest():
            raise ValueError("The app version differs from the Linux package version")
    expected = dict(desk_files())
    desk_entries = {name for name in hashes if name.startswith(("ui/", "notices/"))}
    unexpected = desk_entries - expected.keys() - set(RUNTIME_NOTICES)
    if unexpected:
        raise ValueError(f"Unexpected desk resources: {sorted(unexpected)}")
    for name, path in expected.items():
        if hashes.get(name) != hashlib.sha256(path.read_bytes()).hexdigest():
            raise ValueError(f"Missing or different desk resource: {name}")
    for name, path in PORTABLE_FILES.items():
        if hashes.get(name) != hashlib.sha256(path.read_bytes()).hexdigest():
            raise ValueError(f"Missing or different portable installer resource: {name}")


def assemble(staging):
    (staging / "version.txt").write_bytes(version_bytes())
    for name, source in desk_files():
        path = staging / name
        path.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, path)
    shutil.copyfile(HERE / "START-HERE.txt", staging / "START-HERE.txt")
    for name, source in PORTABLE_FILES.items():
        path = staging / name
        path.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, path)
        path.chmod(0o755 if name == "install.sh" else 0o644)
    with (staging / "files.sha256").open("x", encoding="utf-8", newline="\n") as manifest:
        for path in sorted(staging.rglob("*")):
            if path.is_file() and path.name != "files.sha256":
                with path.open("rb") as data:
                    manifest.write(f"{digest(data)}  {path.relative_to(staging).as_posix()}\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--stage", type=Path)
    mode.add_argument("--verify", type=Path)
    parser.add_argument("--arch", choices=MACHINE, required=True)
    args = parser.parse_args()
    if args.stage:
        assemble(args.stage)
    else:
        verify(args.verify, args.arch)
        print(f"Verified {args.verify}")
