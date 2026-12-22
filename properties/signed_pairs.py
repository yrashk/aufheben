"""Enumerate reachable starts and failing thresholds for small signed clone pairs."""
import argparse
from itertools import product
import json
from pathlib import Path

import oracle
import reference as ref

RANGES = [(-1, 1), (-2, 2), (-3, 1), (-1, 3), (-3, 3), (-4, 2), (-5, 5)]


OFFSET_RANGES = [(1, 1), (-1, -1), (3, 7), (-7, -3)]
for power in (53, 63, 127, 256):
    base = 1 << power
    OFFSET_RANGES.extend([(base-1, base+1), (-base-1, 1-base)])


def starts(lo, hi):
    """Find an actual generation seed for every ordered pair, including ties."""
    missing = set(product(range(lo, hi+1), repeat=2))
    program = dict(kind="streams", lo=lo, hi=hi, steps=[["clone", 0], ["int", 1], ["int", 1]])
    for seed in range(10000):
        pair = tuple(oracle.record(program, seed, 1)["trace"][0]["draws"])
        if pair in missing:
            missing.remove(pair)
            yield program, pair, seed
        if not missing:
            return
    raise RuntimeError((lo, hi, sorted(missing)))


def thresholds(pair, lo, hi):
    # Sweep toward the sum of the two simplest allowed values. Include
    # both directions at that sum. Every case fails on its first callback.
    total = sum(pair)
    center = 2 * max(lo, min(0, hi))
    for target in range(center, total+1):
        yield dict(fail_at=target)
    for target in range(total, center+1):
        yield dict(fail_at=2*lo, fail_through=target)


def minimum(program):
    """Independent finite search, preferring positive values at a tie."""
    lo, hi = program["lo"], program["hi"]
    values = sorted(range(lo, hi+1), key=lambda x: (abs(x), x < 0))
    return next([x, y] for x, y in product(values, repeat=2)
                if program["fail_at"] <= x+y <= program.get("fail_through", 2*hi))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--offsets", action="store_true", help="test bounds excluding zero")
    args = parser.parse_args()
    ranges = OFFSET_RANGES if args.offsets else RANGES
    ref.corpus(seeds=())
    inputs = []
    count = calls = 0
    for lo, hi in ranges:
        for program, pair, seed in starts(lo, hi):
            count += 1
            for predicate in thresholds(pair, lo, hi):
                p = dict(program, shrink=True, **predicate)
                run = oracle.record(p, seed, 1)
                calls += len(run["trace"])
                if (run["trace"][0]["draws"] != list(pair)
                        or run["result"].get("draws") != minimum(p)):
                    raise ValueError((p, seed, pair, run["result"], minimum(p)))
                inputs.append(dict(program=p, seed=seed, budget=1))
    batch = dict(family="clone-pair-grid", inputs=inputs, findings=[], cases=len(inputs))
    report = dict(hegeltest=ref.h.__version__, libhegel=ref.h._native.version(), batches=[batch])
    # Recheck reads report inputs as Python integers and applies wire
    # tags only when dispatching to a worker.
    args.out.write_text(json.dumps(report, sort_keys=True) + "\n")
    print(f"{count} distinct starts across {len(ranges)} ranges, {len(inputs)} runs, {calls} calls")


if __name__ == "__main__":
    main()
