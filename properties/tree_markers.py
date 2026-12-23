"""Cross-check forced and ordinary decisions during recursive failure replay."""
import argparse
import base64
import json
from pathlib import Path
import shlex
import subprocess

from conformance import difference, request
from mixed_campaign import payload, reference
from oracle import validate_tree
from reference import h

PROGRAM = dict(kind="tree", depth=0, leaves=1, lo=1, hi=3)
FALSE, TRUE = b"\x01\x00", b"\x01\x01"


def number(n):
    return bytes([0, 10, 1, 0, 0, 0, n])


def blob(records):
    raw = bytes([0]) + len(records).to_bytes(4, "little") + b"".join(records)
    return base64.b64encode(raw).decode()


def examples():
    # Every branch is forced to a leaf. Only the third stop is forced.
    for count in (1, 2, 3):
        records, nodes = [], []
        for n in range(1, count + 1):
            retry = n < count
            records.extend([FALSE, number(n), TRUE if retry else FALSE])
            nodes.extend([
                dict(type="boolean", value=False, was_forced=True, constraints=dict(p=0.0)),
                dict(type="integer", value=n, was_forced=False,
                     constraints=dict(min_value=1, max_value=3, shrink_towards=0, weights=None)),
                dict(type="boolean", value=retry, was_forced=n == 3, constraints=dict(p=0.5)),
            ])
        event = dict(draws=[count], choice_nodes=nodes, phase="final", verdict="fail")
        validate_tree(PROGRAM, dict(event, verdict="pass"))
        canonical = dict(event=event, blob=blob(records))
        yield f"stop-{count}", records, canonical
        yield f"omit-{count}", records[:-1], canonical if count == 3 else None
        if count == 1:
            yield "branch-true", [TRUE] + records[1:], canonical
            yield "branch-int", [number(2)] + records[1:], canonical
            yield "suffix", records + [TRUE], canonical
        if count == 3:
            yield "forced-true", records[:-1] + [TRUE], canonical
            yield "forced-int", records[:-1] + [number(2)], canonical


def probes():
    for name, records, expected in examples():
        encoded = blob(records)
        # The reference exposes the final draw but no nodes during explicit replay.
        try:
            event, _ = reference(dict(program=PROGRAM, seed=0), encoded)
        except h.errors.DidNotReproduce:
            if expected is not None:
                raise
        else:
            if expected is None or difference(expected["event"]["draws"], event["draws"]):
                raise ValueError(("unexpected reference outcome", name, event))
        yield name, encoded, expected


def mismatch(response, expected):
    if expected is None:
        return None if response.get("error") else "accepted missing ordinary marker"
    if response.get("error"):
        return "rejected"
    diff = difference(expected["event"], response.get("event"))
    if diff:
        return str(diff)
    if payload(response["blob"]) != payload(expected["blob"]):
        return "incorrect consumed tape"
    return None


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--worker", nargs=2, action="append", required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    cases = list(probes())
    report = dict(revision=subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip(),
                  hegeltest=h.__version__, libhegel=h._native.version(), program=PROGRAM,
                  cases={name: dict(blob=b, expected=exp) for name, b, exp in cases}, workers={})
    for name, cmd in args.worker:
        if name in report["workers"]:
            parser.error("duplicate worker")
        errors = {}
        with subprocess.Popen(shlex.split(cmd), stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as w:
            for label, b, expected in cases:
                actual = request(w, dict(op="replay", program=PROGRAM, blob=b))
                problem = mismatch(actual, expected)
                if problem:
                    errors[label] = problem
            w.stdin.close()
            if w.wait():
                raise RuntimeError(name)
        report["workers"][name] = errors
        print(name, len(cases)-len(errors), "/", len(cases), flush=True)
    args.out.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")
    if any(report["workers"].values()):
        raise SystemExit(1)


if __name__ == "__main__":
    main()
