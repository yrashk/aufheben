"""Exercise lossless integer leaves inside bounded binary trees."""
import argparse
import json
from pathlib import Path
import shlex
import subprocess

from differential import BUDGETS, Campaign, exercise, g, h


def draw(tc, salt):
    # The endpoints exercise the signed minimum tag and the loss of low
    # bits if a JSON implementation passes integral values through a double.
    edge = tc.draw(g.sampled_from([-(2**63), 2**63-1, -(2**53), 2**53, -(2**31), 2**31]))
    width = tc.draw(g.sampled_from([0, 1, 2, 7, 127, 128, 255, 256]))
    lo = edge if edge < 0 else edge-width
    p = dict(kind="tree", depth=tc.draw(g.integers(0, 7)), leaves=tc.draw(g.integers(1, 16)),
             lo=lo, hi=lo+width)
    seed = tc.draw(g.integers(0, 2**64-1)) ^ salt
    return dict(program=p, seed=seed, budget=tc.draw(g.sampled_from(BUDGETS)))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--worker", required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--seed", type=int, required=True)
    parser.add_argument("--cases", type=int, default=64)
    parser.add_argument("--control", action="store_true")
    args = parser.parse_args()
    if not 0 <= args.seed < 2**64 or args.cases < 1:
        parser.error("expected a u64 seed and positive case count")
    with subprocess.Popen(shlex.split(args.worker), stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, text=True) as worker:
        batch = exercise(Campaign(worker, args.control), "tree-integers", args.seed, args.cases,
                         make_case=lambda tc: draw(tc, args.seed))
        worker.stdin.close()
        if worker.wait():
            raise RuntimeError(args.worker)
    report = dict(hegeltest=h.__version__, libhegel=h._native.version(), seed=args.seed,
                  cases=args.cases, control=args.control, batches=[batch])
    args.out.write_text(json.dumps(report, indent=2, allow_nan=False) + "\n")
    print(batch["failures"], "differences in", batch["cases"], "cases")
    if batch["failures"]:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
