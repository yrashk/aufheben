"""Vary the serialized integer width around the short encoder cutoff."""
import argparse
import json
from pathlib import Path
import shlex
import subprocess

from differential import Campaign, exercise, g, h


def program(size, period, start, negative):
    # Four bytes of count, two tags and four bytes of length. At 147
    # bytes, the final zero is required because byte 136 has its sign set.
    n = size - 10
    body = bytearray((start + i % period) % 256 for i in range(n - 1))
    if size == 147:
        body[-1] = 128
        body.append(0)
    else:
        body.append(1)
    x = int.from_bytes(body, "little")
    if negative:
        x = -x-1
    return dict(kind="integer", lo=x, hi=x, fail_at=x)


def make_case(tc):
    size = tc.draw(g.sampled_from([129, 127, 128, 130, 131, 137, 138, 139, 145, 146, 147]))
    period = tc.draw(g.sampled_from([1, 2, 3, 7, 13, 31, 61, 97, 127, 129]))
    p = program(size, period, tc.draw(g.integers(0, 255)), tc.draw(g.booleans()))
    return dict(program=p, seed=tc.draw(g.integers(0, 2**64-1)), budget=1)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--seed', type=int, required=True)
    ap.add_argument('--cases', type=int, default=96)
    ap.add_argument('--out', type=Path, required=True)
    ap.add_argument('--worker', required=True)
    args = ap.parse_args()
    with subprocess.Popen(shlex.split(args.worker), stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, text=True) as worker:
        batch = exercise(Campaign(worker), 'long-tapes', args.seed, args.cases, make_case=make_case)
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
