"""Stage the managed hosts' exact editor payload, without touching preview profiles."""

import argparse
from pathlib import Path
import shutil
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from desk_payload import desk_files, version_bytes


def stage(destination):
    files = dict(desk_files())
    for name, source in files.items():
        target = destination / name
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, target)
    (destination / "version.txt").write_bytes(version_bytes())
    # Detect both changed bytes and stale UI files that would otherwise be
    # exposed by WebView2's folder mapping or the GTK resource handler.
    ui = destination / "ui"
    actual = {p.relative_to(destination).as_posix() for p in ui.rglob("*") if p.is_file()}
    if actual != {name for name in files if name.startswith("ui/")}:
        raise ValueError(f"Unexpected editor files. Rebuild with a clean {ui} folder.")
    for name, source in files.items():
        if (destination / name).read_bytes() != source.read_bytes():
            raise ValueError(f"Preview payload differs from release for {name}")
    print(f"Verified {len(files)} shared editor, resource and license files.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    stage(parser.parse_args().destination)
