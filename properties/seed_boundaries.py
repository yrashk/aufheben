"""Detect loss of low seed bits and integer endpoints through a worker's JSON transport."""
import json
from pathlib import Path
import sys


def cases():
    # Adjacent seeds can round to the same binary64 or cross a signed boundary.
    seeds = [0, 1, *(2**bit + delta for bit in (53, 63) for delta in (-1, 0, 1)),
             2**64 - 2, 2**64 - 1]
    bounds = [(-127, 255), (2**53 - 2, 2**53 + 3), (-2**53 - 3, -2**53 + 2),
              (2**63 - 6, 2**63 - 1), (-2**63, -2**63 + 5)]
    for seed in seeds:
        yield dict(program=dict(kind='boolean'), seed=seed, budget=32)
        for lo, hi in bounds:
            yield dict(program=dict(kind='integer', lo=lo, hi=hi), seed=seed, budget=13)


if __name__ == '__main__':
    from reference import h
    report = dict(hegeltest=h.__version__, libhegel=h._native.version(),
                  examples=[dict(case=case) for case in cases()])
    Path(sys.argv[1]).write_text(json.dumps(report, indent=2, allow_nan=False) + '\n')
