#!/usr/bin/env python3
"""Replay the stock two ordinary fields in LoomDesktop demo/input.loom."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import struct
import subprocess
import sys
import tempfile

FIELD = re.compile(
    r'LoomDesktop: field (\d+) (secure|"(?:[^"\\]|\\.)*") selection '
    r'(\d+)\.\.(\d+) marked (none|\d+\.\.\d+) undo (\d+) caret '
    r'\S+ \S+ \S+ \S+$'
)
ALLOWED = {'""', '"base"', '"base!"', '"side"'}
A = ["--click", "200,133", "--commit", "base", "--commit", "!"]
TO_B = ["--key", "tab", "--commit", "side", "--key", "shift-tab"]
UNDO = ["--key", "ctrl-z"]
REDO = ["--key", "ctrl-shift-z"]
READ_B = ["--key", "tab"]
CASES = {
    "same": A + UNDO,
    "route": A + TO_B + READ_B,
    "undo": A + TO_B + UNDO + READ_B,
    "redo": A + TO_B + UNDO + REDO + READ_B,
}


def file_sha(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def read_pose(stderr):
    phases = []
    for line in stderr.decode("utf-8", errors="replace").splitlines():
        match = FIELD.fullmatch(line)
        if not match:
            continue
        i, value, anchor, caret, marked, depth = match.groups()
        if value not in ALLOWED or marked != "none":
            raise ValueError("unexpected field/content/marked trace; not recorded")
        row = dict(text=value[1:-1], selection=[int(anchor), int(caret)], marked=marked, undo=int(depth))
        if not phases or phases[-1]["session"] != int(i):
            phases.append(dict(session=int(i), rows=[]))
        phases[-1]["rows"].append(row)
    if not phases:
        raise ValueError("no stock field trace")
    return phases


def run_case(root, stage, steps, binary, screen):
    folder = root / stage
    folder.mkdir(mode=0o700)
    env = os.environ.copy()
    for key in ("DISPLAY", "WAYLAND_DISPLAY", "WAYLAND_SOCKET"):
        env.pop(key, None)
    for var in ("HOME", "XDG_RUNTIME_DIR", "XDG_CACHE_HOME", "XDG_CONFIG_HOME",
                "XDG_DATA_HOME", "MESA_SHADER_CACHE_DIR", "TMPDIR"):
        loc = folder / var.lower()
        loc.mkdir(mode=0o700)
        env[var] = str(loc)
    out = folder / "shot.png"
    command = [str(binary), str(screen), "--verbose", "--size", "420x560", "--scale", "1",
               *steps, "--shot", str(out)]
    done = subprocess.run(command, cwd=folder, env=env, stdin=subprocess.DEVNULL,
                          stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=30)
    if done.returncode:
        raise ValueError(f"{stage}: LoomDesktop returned {done.returncode}; no trace recorded")
    with out.open("rb") as f:
        header = f.read(24)
        if len(header) != 24 or header[:16] != b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR":
            raise ValueError(f"{stage}: invalid PNG")
        dims = struct.unpack(">II", header[16:24])
        f.seek(-12, 2)
        if dims != (420, 560) or f.read() != b"\0\0\0\0IEND\xaeB\x60\x82":
            raise ValueError(f"{stage}: incomplete PNG or unexpected dimensions {dims}")
    if out.stat().st_size <= 1024:
        raise ValueError(f"{stage}: PNG too small")
    phases = read_pose(done.stderr)
    report = dict(png=dict(sha256=file_sha(out), bytes=out.stat().st_size, dims=dims), phases=phases)
    (folder / "trace.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    return report


def check(stage, data):
    phases = data["phases"]
    ids = [phase["session"] for phase in phases]
    ends = [phase["rows"][-1] for phase in phases]
    print(f"{stage}: sessions={ids} ends={[(r['text'], r['selection'], r['undo']) for r in ends]} "
          f"png={data['png']['bytes']}B sha256={data['png']['sha256']}")
    if stage == "same":
        if len(ids) != 1 or ids[0] == 0:
            raise ValueError("same: more than one live focus or no live focus")
        return (ends[0]["text"], ends[0]["undo"], ends[0]["selection"]) == ("base", 1, [4, 4])
    if len(ids) != 4 or 0 in ids or len(set(ids)) != 4:
        raise ValueError(f"{stage}: A/B/A/B did not obtain four distinct live session IDs")
    if (ends[0]["text"], ends[0]["undo"], ends[1]["text"], ends[3]["text"]) != ("base!", 2, "side", "side"):
        raise ValueError(f"{stage}: stock A/B routes or persistence were not observed")
    if stage == "route":
        return ends[2]["text"] == "base!" and ends[2]["selection"] == [0, 5]
    if stage == "undo":
        return (ends[2]["text"], ends[2]["undo"], ends[2]["selection"]) == ("base", 1, [4, 4])
    restored = any((row["text"], row["undo"]) == ("base", 1) for row in phases[2]["rows"])
    return restored and (ends[2]["text"], ends[2]["undo"], ends[2]["selection"]) == ("base!", 2, [0, 5])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    parser.add_argument("screen", type=Path)
    args = parser.parse_args()
    if not args.binary.is_absolute() or not args.screen.is_absolute():
        parser.error("binary and stock demo/input.loom paths must be absolute")
    try:
        # Only the public demo is permitted: unrecognized field contents are never written to trace.
        binary, screen = args.binary.resolve(strict=True), args.screen.resolve(strict=True)
        if screen.name != "input.loom" or screen.parent.name != "demo":
            parser.error("expected the stock demo/input.loom")
        text = screen.read_text(encoding="utf-8")
        if not all(token in text for token in ('state query = ""', 'state note = ""', 'state secret = ""',
                                                'SearchField(text: $query', 'TextField(text: $note')):
            parser.error("stock input fixture markers are missing")
        root = Path(tempfile.mkdtemp(prefix="run-", dir=Path(__file__).resolve().parent))
        print(f"output={root}\nbinary_sha256={file_sha(binary)}\nfixture_sha256={file_sha(screen)}", flush=True)
        checks = {}
        for stage, steps in CASES.items():
            checks[stage] = check(stage, run_case(root, stage, steps, binary, screen))
        print(" ".join(f"{key}={'PASS' if passed else 'FAIL'}" for key, passed in checks.items()))
        if not checks["same"] or not checks["route"]:
            return 2
        return 0 if all(checks.values()) else 1
    except (OSError, ValueError, subprocess.TimeoutExpired) as exc:
        # Never echo stdout/stderr or unrecognized trace values.
        print(f"UNVERIFIED: {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
