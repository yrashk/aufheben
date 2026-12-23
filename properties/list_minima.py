"""Supplementary shrink histories with three to five required elements."""
import argparse
import json
from pathlib import Path
import shlex
import subprocess

from differential import BUDGETS, Campaign, exercise, g, h


def draw_case(tc, seed, *, multiple=False, extra=False, seams=False):
    minimum = tc.draw(g.integers(3, 5))
    # Cross powers of two to exercise multi-step transfer and bisection.
    upper = tc.draw(g.sampled_from((7, 8, 9, 15, 16, 17, 31, 32, 33)) if seams else g.integers(1, 5))
    maximum = minimum + tc.draw(g.integers(1, 3))
    if extra:
        # Even a full prefix at the upper bound needs an optional element.
        low, high = minimum * upper + 1, maximum * upper
    elif multiple or seams:
        low, high = upper + 1, minimum * upper
    else:
        low, high = 1, upper
    program = dict(kind="list", lo=0, hi=upper, minimum=minimum,
                   maximum=maximum,
                   fail_at=tc.draw(g.integers(low, high)))
    return dict(program=program, seed=tc.draw(g.integers(0, 2**64-1)) ^ seed,
                budget=tc.draw(g.sampled_from(BUDGETS)))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--worker", required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--cases", type=int, default=24)
    parser.add_argument("--seed", type=int, default=1451872)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--extra", action="store_true",
                      help="require more elements than the mandatory prefix can supply")
    mode.add_argument("--multiple", action="store_true",
                      help="require at least two nonzero elements for failure")
    mode.add_argument("--seams", action="store_true",
                      help="require multiple elements with bounds around 8, 16 and 32")
    args = parser.parse_args()
    family = "sum-minima"
    if args.extra:
        family += "-extra"
    elif args.seams:
        family += "-seams"
    elif args.multiple:
        family += "-multiple"
    if args.cases < 1 or not 0 <= args.seed < 2**64:
        parser.error("expected a positive case count and a u64 seed")
    with subprocess.Popen(shlex.split(args.worker), stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, text=True) as worker:
        batch = exercise(Campaign(worker), family, args.seed, args.cases,
                         make_case=lambda tc: draw_case(tc, args.seed, multiple=args.multiple,
                                                        extra=args.extra, seams=args.seams))
    report = dict(seed=args.seed, cases=args.cases, control=False,
                  hegeltest=h.__version__, libhegel=h._native.version(), batches=[batch])
    args.out.write_text(json.dumps(report, indent=2) + "\n")
    print(batch["failures"], "/", batch["cases"], "mismatches")
    return int(bool(batch["failures"]))


if __name__ == "__main__":
    raise SystemExit(main())
