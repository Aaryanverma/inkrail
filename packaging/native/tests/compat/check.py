"""Run after cargo build, with the path to the host platform's inkrail_core library."""

import argparse
import ctypes as c
import json
from pathlib import Path
import subprocess
import tempfile
import uuid


def managed_host(scratch):
    # Build the actual managed storage implementation without WebView2 or GTK.
    project = Path(__file__).with_name("Compat.csproj")
    output = scratch / "runner"
    subprocess.run([
        "dotnet", "build", project, "--disable-build-servers", "--configuration", "Release", "--output", output,
        f"-p:BaseIntermediateOutputPath={scratch / 'obj'}/",
        f"-p:RestoreSources={scratch}", "-p:NuGetAudit=false",
    ], check=True)

    def run(profile, *commands):
        return json.loads(subprocess.check_output(
            ["dotnet", output / "Compat.dll", profile], input=json.dumps(commands).encode()
        ))

    return run


def native_host(path):
    api = c.CDLL(str(path.resolve()))
    pointer, string = c.c_void_p, c.c_char_p
    api.inkrail_core_new.argtypes = [string]
    api.inkrail_core_new.restype = pointer
    api.inkrail_core_token.argtypes = [pointer]
    api.inkrail_core_token.restype = string
    api.inkrail_core_dispatch.argtypes = [pointer, string, c.POINTER(c.c_int), string]
    api.inkrail_core_dispatch.restype = pointer
    for free in (api.inkrail_core_free, api.inkrail_string_free):
        free.argtypes = [pointer]
        free.restype = None

    def run(profile, *commands):
        core = api.inkrail_core_new(str(profile).encode())
        if not core:
            raise RuntimeError(f"Could not open {profile}")
        try:
            token = api.inkrail_core_token(core).decode()
            results = []
            for seq, (op, args) in enumerate([("boot", {}), *commands], 1):
                packet = json.dumps(dict(id=seq, token=token, op=op, args=args)).encode()
                action = c.c_int()
                raw = api.inkrail_core_dispatch(core, packet, c.byref(action), None)
                if not raw:
                    raise RuntimeError(f"No native reply to {op}")
                try:
                    script = c.string_at(raw).decode()
                finally:
                    api.inkrail_string_free(raw)
                # Decode the exact reply envelope without executing any JavaScript.
                prefix = "window.__inkrailReply(JSON.parse("
                if not script.startswith(prefix) or not script.endswith("))"):
                    raise RuntimeError(f"Unexpected native reply to {op}")
                reply = json.loads(json.loads(script[len(prefix):-2]))
                if reply["id"] != seq or action.value or reply.get("error"):
                    raise RuntimeError(f"Failed native {op}: {reply}")
                results.append(reply["value"])
            return results
        finally:
            api.inkrail_core_free(core)

    return run


def round_trip(profile, writer, editor):
    profile.mkdir(mode=0o700)
    key = {"id": str(uuid.uuid4()).upper()}
    original = {
        **key, "privateTitle": "A note for June", "text": "Dear June,\f🌷 “Hello”",
        "createdAt": "2025-05-06T09:30:00.250+05:30", "modifiedAt": "2025-05-06T04:00:00.250Z",
        "formatting": [{"location": 0, "length": 4, "emphasis": 1}],
        "seal": {"text": "June", "shape": "round", "color": "navy"},
    }
    draft = dict(original, text=original["text"] + "\nA draft", modifiedAt="2025-05-06T04:01:00Z")
    final = dict(original, text=original["text"] + "\nSigned", modifiedAt="2025-05-06T04:02:00Z")
    prefs = {"selectedID": key["id"], "preferences": {"typewriterSound": "office", "nightMode": True}}
    patch = {"selectedID": key["id"], "preferences": {"nightMode": False}}
    versions = ("versions", key)
    trash = ("list", {"trash": True})

    boot, _, _ = writer(profile, ("save", original), ("settings", prefs))
    assert boot["available"] and boot["pages"] == []
    boot, _, _, before, _, after, _ = editor(
        profile, ("settings", patch), ("save", draft), versions, ("save", final), versions, ("trash", key)
    )
    assert boot["available"] and boot["pages"] == [original] and not boot["warnings"]
    assert boot["settings"] == prefs
    assert before == {"pages": [original], "warnings": []}
    assert after == {"pages": [draft, original], "warnings": []}

    library = profile / "Library"
    backup = key["id"] + ".json.bak"
    assert json.loads((library / "Recently Deleted" / backup).read_bytes()) == draft
    receipt = library / "Recently Deleted" / (key["id"] + ".trashinfo")
    record = json.loads(receipt.read_bytes())
    assert record["version"] == 1 and record["id"] == key["id"] and record["deletedAt"] > 0
    boot, deleted, restored, history = writer(profile, trash, ("restore", key), versions)
    assert boot["available"] and not boot["pages"] and not boot["trashWarning"]
    assert boot["settings"]["selectedID"] == key["id"]
    assert boot["settings"]["preferences"] == {"typewriterSound": "office", "nightMode": False}
    assert deleted == {"pages": [final], "warnings": []}
    assert restored == final and history == after and not receipt.exists()
    assert json.loads((library / "Letters" / backup).read_bytes()) == draft
    boot, deleted, history = editor(profile, trash, versions)
    assert boot["pages"] == [final] and not boot["warnings"]
    assert deleted == {"pages": [], "warnings": []} and history == after


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("library", type=Path)
    args = parser.parse_args()
    if not __debug__:
        parser.error("Run without Python optimization to enable assertions.")
    with tempfile.TemporaryDirectory(prefix="inkrail-compat-") as folder:
        root = Path(folder).resolve()
        rust = native_host(args.library)
        dotnet = managed_host(root)
        round_trip(root / "managed-first", dotnet, rust)
        round_trip(root / "native-first", rust, dotnet)
    print("Passed Rust and .NET letter, preferences, history, trash and restore round trips.")
