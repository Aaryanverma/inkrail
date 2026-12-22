"""Pin the tap to a stable Inkrail release without downgrading a newer cask."""

import argparse
import re
from pathlib import Path


VERSION = r"[0-9]+\.[0-9]+\.[0-9]+"
SHA256 = r"[0-9a-f]{64}"
CASK = Path("Casks/inkrail.rb")


def version_key(version):
    return tuple(map(int, version.split(".")))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("tag")
    parser.add_argument("sha256")
    args = parser.parse_args()
    if not re.fullmatch("v" + VERSION, args.tag) or not re.fullmatch(SHA256, args.sha256):
        parser.error("Expected a stable vX.Y.Z tag and the SHA-256 of Inkrail.zip")

    version = args.tag[1:]
    original = CASK.read_text()
    version_line = re.compile(rf'^  version "({VERSION})"$', re.MULTILINE)
    hash_line = re.compile(rf'^  sha256 "{SHA256}"$', re.MULTILINE)
    versions = version_line.findall(original)
    if len(versions) != 1 or len(hash_line.findall(original)) != 1:
        raise SystemExit(f"Expected one version and one sha256 in {CASK}")
    if version_key(version) < version_key(versions[0]):
        print(f"Skipping {args.tag}, the cask already points to {versions[0]}")
        return

    updated = version_line.sub(f'  version "{version}"', original)
    updated = hash_line.sub(f'  sha256 "{args.sha256}"', updated)
    if updated != original:
        CASK.write_text(updated)


if __name__ == "__main__":
    main()
