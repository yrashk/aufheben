"""Supplementary shrink histories with three to five required elements."""
import argparse
import json
from pathlib import Path
import shlex
import subprocess

from differential import BUDGETS, Campaign, exercise, g, h


def draw_case(tc, seed):
    minimum = tc.draw(g.integers(3, 5))
    upper = tc.draw(g.integers(1, 5))
    # A single nonzero element suffices. Required zeroes create repeated
    # windows even after successful span deletions have stopped.
    program = dict(kind="list", lo=0, hi=upper, minimum=minimum,
                   maximum=minimum + tc.draw(g.integers(1, 3)),
                   fail_at=tc.draw(g.integers(1, upper)))
    return dict(program=program, seed=tc.draw(g.integers(0, 2**64-1)) ^ seed,
                budget=tc.draw(g.sampled_from(BUDGETS)))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--worker", required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--cases", type=int, default=24)
    parser.add_argument("--seed", type=int, default=1451872)
    args = parser.parse_args()
    if args.cases < 1 or not 0 <= args.seed < 2**64:
        parser.error("expected a positive case count and a u64 seed")
    with subprocess.Popen(shlex.split(args.worker), stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, text=True) as worker:
        batch = exercise(Campaign(worker), "sum-minima", args.seed, args.cases,
                         make_case=lambda tc: draw_case(tc, args.seed))
    report = dict(seed=args.seed, cases=args.cases, control=False,
                  hegeltest=h.__version__, libhegel=h._native.version(), batches=[batch])
    args.out.write_text(json.dumps(report, indent=2) + "\n")
    print(batch["failures"], "/", batch["cases"], "mismatches")
    return int(bool(batch["failures"]))


if __name__ == "__main__":
    raise SystemExit(main())
