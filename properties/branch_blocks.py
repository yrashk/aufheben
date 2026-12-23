"""Probe how equal-width integers share DEFLATE matches across child records."""
import argparse
import json
from pathlib import Path
import shlex
import subprocess

from differential import Campaign, exercise, g, h


def make_case(tc):
    # The distance between equal suffixes depends on the record headers as
    # well as the number of bytes in the integer. Keep the domain a singleton
    # to isolate encoding and avoid changes to the shrink schedule.
    n = tc.draw(g.integers(1, 129))
    x = 1 << (8*(n-1))
    if tc.draw(g.booleans()):
        x = -1-x
    sibling = tc.draw(g.booleans())
    steps = [['clone', 0]]
    if sibling:
        steps.append(['clone', 0])
    steps.extend([['int', 1], ['int', 2 if sibling else 1]])
    p = dict(kind='streams', lo=x, hi=x, steps=steps, fail_at=2*x)
    return dict(program=p, seed=tc.draw(g.integers(0, 2**64-1)), budget=1)


def varied(tc):
    # Equal and unequal suffixes produce different candidates in the
    # match chain, even when the signed widths are identical.
    bits = tc.draw(g.sampled_from([296, 448, 479, 480, 495, 496, 512, 768, 1008, 1023, 1024, 1087]))
    base = 1 << bits
    a = base + tc.draw(g.integers(0, 255))
    b = base + tc.draw(g.sampled_from([0, 1, 127, 128, 255, a-base]))
    if tc.draw(g.booleans()):
        a, b = -a-1, -b-1
    sibling = tc.draw(g.booleans())
    steps = [['clone', 0]]
    if sibling:
        steps.append(['clone', 0])
    steps.extend([['int', 1, a, a], ['int', 2 if sibling else 1, b, b]])
    p = dict(kind='streams', lo=0, hi=1, steps=steps, fail_at=a+b)
    return dict(program=p, seed=tc.draw(g.integers(0, 2**64-1)), budget=1)


def shrinking(tc):
    # Exercise compression after reduction. The offsets are close together
    # even when the signed representation grows by a byte across a seam.
    bits = tc.draw(g.sampled_from([479, 480, 495, 496, 511, 512, 767, 1007, 1008]))
    pivot = 1 << bits
    size = tc.draw(g.sampled_from([1, 7, 31, 127, 255, 256, 1023]))
    lo = pivot - tc.draw(g.integers(0, size))
    hi = lo + size
    if tc.draw(g.booleans()):
        lo, hi = -hi, -lo
    depth = tc.draw(g.integers(1, 5))
    steps = [['clone', i] for i in range(depth)] + [['int', depth], ['int', depth]]
    # Exclude the trivial pair closest to zero in both directions.
    distance = tc.draw(g.integers(1, size))
    start, end = (2*lo+distance, 2*hi) if lo > 0 else (2*lo, 2*hi-distance)
    p = dict(kind='streams', steps=steps, lo=lo, hi=hi, shrink=True,
             fail_at=start, fail_through=end)
    return dict(program=p, seed=tc.draw(g.integers(0, 2**64-1)),
                budget=tc.draw(g.sampled_from([1, 2, 9, 10, 11, 32])))


def probe():
    # The two magnitudes differ by one. A different match search can
    # change the envelope even below the previous 147-byte limit.
    x = 1 << 480
    p = dict(kind='streams', lo=0, hi=1, fail_at=2*x+1,
             steps=[['clone', 0], ['int', 1, x, x], ['int', 1, x+1, x+1]])
    return dict(program=p, seed=42, budget=1)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--seed', type=int, required=True)
    ap.add_argument('--cases', type=int, default=128)
    ap.add_argument('--out', type=Path, required=True)
    ap.add_argument('--worker', required=True)
    modes = ap.add_mutually_exclusive_group()
    modes.add_argument('--varied', action='store_true')
    modes.add_argument('--shrinking', action='store_true')
    args = ap.parse_args()
    with subprocess.Popen(shlex.split(args.worker), stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, text=True) as worker:
        generator = shrinking if args.shrinking else varied if args.varied else make_case
        batch = exercise(Campaign(worker), 'branch-blocks', args.seed, args.cases,
                         make_case=generator)
        worker.stdin.close()
        if worker.wait():
            raise RuntimeError(args.worker)
    report = dict(hegeltest=h.__version__, libhegel=h._native.version(), seed=args.seed,
                  cases=args.cases, batches=[batch])
    args.out.write_text(json.dumps(report, indent=2) + '\n')
    print(batch['failures'], 'differences in', len(batch['inputs']), 'inputs')
    return int(bool(batch['failures']))


if __name__ == '__main__':
    raise SystemExit(main())
