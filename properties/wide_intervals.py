"""Slide a fixed-width interval across a power of two without changing the seed."""
import json
from pathlib import Path
import sys


def cases():
    for exponent in (127, 128, 1024):
        pivot = 1 << exponent
        for span in (1, 2, 3, 255, 256, 257, 2**64):
            for shift in (-1, 0, 1):
                hi = pivot + shift
                lo = hi - span
                for a, b in ((lo, hi), (-hi-1, -lo-1)):
                    yield dict(program=dict(kind='integer', lo=a, hi=b), seed=42, budget=8)


if __name__ == '__main__':
    from reference import h
    sample = dict(hegeltest=h.__version__, libhegel=h._native.version(),
                  examples=[dict(case=case) for case in cases()])
    Path(sys.argv[1]).write_text(json.dumps(sample, indent=2) + '\n')
