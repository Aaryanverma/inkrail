"""Assemble a portable Inkrail ZIP from a published Windows host and the shared desk."""

import argparse
import hashlib
import os
from pathlib import Path
import struct
import sys
from tempfile import NamedTemporaryFile
from zipfile import ZIP_DEFLATED, ZipFile


HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from desk_payload import desk_files, version_bytes

MACHINES = {"x64": 0x8664, "arm64": 0xAA64}


def verify_host(executable, architecture):
    with executable.open("rb") as host:
        if host.read(2) != b"MZ":
            raise ValueError(f"{executable.name} is not a Windows executable")
        host.seek(0x3C)
        pe_offset, = struct.unpack("<I", host.read(4))
        host.seek(pe_offset)
        if host.read(4) != b"PE\0\0":
            raise ValueError(f"{executable.name} has no PE signature")
        machine, = struct.unpack("<H", host.read(2))
    if machine != MACHINES[architecture]:
        raise ValueError(f"{executable.name} has machine 0x{machine:04x}, expected {architecture}")


def package_files(host_dir):
    for path in sorted(host_dir.rglob("*")):
        if path.is_file() and path.suffix.lower() not in {".pdb", ".xml"}:
            yield path.relative_to(host_dir).as_posix(), path
    yield from desk_files()
    for name in ("START-HERE.txt", "Check-Inkrail.ps1"):
        yield name, HERE / name


def build_zip(architecture, host_dir, output):
    verify_host(host_dir / "Inkrail.exe", architecture)
    output = output.resolve()
    if output.is_relative_to(host_dir.resolve()):
        raise ValueError("Place the ZIP outside the host publish directory")
    output.parent.mkdir(parents=True, exist_ok=True)
    prefix = f"Inkrail-Windows-{architecture}/"
    version = version_bytes()
    hashes = [f"{hashlib.sha256(version).hexdigest()}  version.txt\n"]
    names = {"files.sha256", "version.txt"}
    with NamedTemporaryFile(dir=output.parent, delete=False) as temp:
        temporary = Path(temp.name)
    try:
        with ZipFile(temporary, "w", compression=ZIP_DEFLATED) as archive:
            archive.writestr(prefix + "version.txt", version)
            for name, path in package_files(host_dir):
                if name.casefold() in names:
                    raise ValueError(f"Duplicate package file: {name}")
                names.add(name.casefold())
                digest = hashlib.sha256()
                with path.open("rb") as source, archive.open(prefix + name, "w") as target:
                    while chunk := source.read(1024 * 1024):
                        digest.update(chunk)
                        target.write(chunk)
                hashes.append(f"{digest.hexdigest()}  {name}\n")
            archive.writestr(prefix + "files.sha256", "".join(hashes).encode("utf-8"))
        os.replace(temporary, output)
    finally:
        temporary.unlink(missing_ok=True)
    print(f"Created {output} with {len(hashes)} files ({architecture})")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--arch", required=True, choices=MACHINES)
    parser.add_argument("--host-dir", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    build_zip(args.arch, args.host_dir, args.output)
