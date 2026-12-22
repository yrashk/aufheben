"""Re-run pinned originals and detect changes even inside known differences."""

import argparse
import json
from pathlib import Path
import subprocess
import sys
import tempfile

from prepare import DEFAULT, HERE, PINS
from run import PEERS, difference


def behavior(report):
    # Runtime patch versions may differ. Check the binding and engine identity.
    data = dict(report)
    identity = dict(data["identity"])
    for key in ("runtime", "java", "compiler"):
        identity.pop(key, None)
    if "compared_to" in identity:
        peer = identity["compared_to"]
        identity["compared_to"] = behavior(peer)
    data["identity"] = identity
    return data


def check(name, cache, directory, peer=False):
    stem = name + ("-vs-" + PEERS[name] if peer else "")
    expected = HERE / "reports" / (stem + ".json")
    path = directory / (stem + ".json")
    if path.resolve() == expected.resolve():
        raise ValueError("choose a separate output directory")
    # A previous result must never make a crashed run look successful.
    with tempfile.TemporaryDirectory(dir=directory) as tmp:
        result = Path(tmp) / path.name
        cmd = [sys.executable, HERE / "run.py", name, "--cache", cache, "--out", result]
        if peer:
            cmd.append("--peer")
        process = subprocess.run(cmd, capture_output=True, text=True, check=False)
        if process.returncode not in (0, 1) or not result.is_file():
            if process.stderr:
                print(process.stderr[-4000:], file=sys.stderr)
            raise RuntimeError(f"{stem} worker failed")
        actual = json.loads(result.read_bytes())
        if process.returncode != int(bool(actual["differences"])):
            raise RuntimeError(f"{stem} inconsistent result")
        result.replace(path)
    reference = json.loads(expected.read_bytes())
    diff = difference(behavior(reference), behavior(actual))
    c = actual["counts"]
    print(
        f"{stem:22} {c['run_matches']:3}/{c['runs']} runs  "
        f"{c['replay_matches']:3}/{c['replays']} replays  "
        + ("unchanged" if diff is None else f"changed at {diff[0]}"),
        flush=True,
    )
    return diff is None


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("projects", metavar="PROJECT", nargs="*", help="default all original projects")
    parser.add_argument("--cache", type=Path, default=DEFAULT)
    parser.add_argument("--out", type=Path)
    args = parser.parse_args()
    projects = args.projects or sorted(PINS)
    if set(projects) - PINS.keys():
        parser.error("available projects are " + ", ".join(sorted(PINS)))
    directory = args.out or args.cache / "results"
    directory.mkdir(parents=True, exist_ok=True)
    failures = []
    for name in projects:
        for peer in [False, True] if PEERS.get(name) in projects else [False]:
            try:
                if check(name, args.cache, directory, peer):
                    continue
            except (OSError, ValueError, RuntimeError) as exc:
                print(name, exc, file=sys.stderr)
            failures.append(name + (" peer" if peer else ""))
    if failures:
        print("Changed or unavailable:", ", ".join(failures), file=sys.stderr)
    return int(bool(failures))


if __name__ == "__main__":
    raise SystemExit(main())
