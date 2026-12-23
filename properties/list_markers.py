"""F220. Compare erased, replaced and missing slots on list replay."""
import argparse
from concurrent.futures import ThreadPoolExecutor
from itertools import product
import json
from pathlib import Path
import subprocess

from list_forced import check, h, ref
from tree_markers import FALSE, TRUE, blob, mismatch, number

PROGRAM = dict(kind="list", minimum=1, maximum=2, lo=0, hi=1, fail_at=1)


def expected(length):
    # Explicit reference replay only reports the draw. Derive the consumed
    # nodes and canonical tape separately, including the forced final stop.
    nodes, records = [], []
    for i in range(length + 1):
        nodes.append(dict(type="boolean", constraints=dict(p=0.6), value=i < length,
                          was_forced=i in (0, 2)))
        if i == length:
            records.append(FALSE)
            break
        records.extend((TRUE, number(1)))
        nodes.append(dict(type="integer", value=1, was_forced=False,
                          constraints=dict(min_value=0, max_value=1, shrink_towards=0, weights=None)))
    return dict(event=dict(draws=[[1]*length], phase="final", verdict="fail", choice_nodes=nodes),
                blob=blob(records))


def examples():
    flags = dict(yes=TRUE, no=FALSE, integer=number(2))
    for name, first in flags.items():
        yield "ordinary-stop-" + name, [first, number(1), FALSE], 1
    for (a, first), (b, last) in product(flags.items(), {**flags, "missing": b""}.items()):
        yield f"full-{a}-{b}", [first, number(1), TRUE, number(1)] + ([last] if last else []), 2
    yield "unused-suffix", [FALSE, number(1), FALSE, TRUE], 1
    yield "ordinary-missing", [TRUE, number(1)], None
    yield "ordinary-integer", [TRUE, number(1), number(1)], None
    yield "element-missing", [FALSE], None
    yield "element-boolean", [FALSE, TRUE, FALSE], None
    yield "element-outside", [FALSE, number(2), FALSE], None


def probes():
    for name, records, length in examples():
        encoded = blob(records)
        try:
            result = ref.record(PROGRAM, 1, encoded)["result"]
        except h.errors.DidNotReproduce:
            if length is not None:
                raise
        else:
            if length is None or result["status"] != "fail" or result["draws"] != [[1]*length]:
                raise ValueError((name, result))
        yield name, dict(op="replay", program=PROGRAM, blob=encoded), expected(length) if length else None


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--worker", nargs=2, action="append", required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    cases = list(probes())
    inputs = {label: case for label, case, _ in cases}
    report = dict(revision=subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip(),
                  hegeltest=h.__version__, libhegel=h._native.version(), program=PROGRAM,
                  cases={k: dict(blob=c["blob"], expected=e) for k, c, e in cases}, workers={})
    with ThreadPoolExecutor(max_workers=3) as pool:
        tasks = {key: pool.submit(check, cmd, inputs) for key, cmd in args.worker}
        for key, task in tasks.items():
            rows = task.result()
            errors = {k: diff for k, _, e in cases if (diff := mismatch(rows[k], e))}
            report["workers"][key] = dict(matched=len(cases)-len(errors), errors=errors)
            print(key, len(cases)-len(errors), "/", len(cases), flush=True)
    args.out.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")


if __name__ == "__main__":
    main()
