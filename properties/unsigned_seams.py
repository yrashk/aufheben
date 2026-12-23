"""Exercise wire tags and landmark selection on both sides of the 256 switch."""
import json
from pathlib import Path
import sys


def cases():
    yield dict(program=dict(kind='dependent', lo=2**63-1, hi=2**63), seed=1, budget=5)
    for pivot in (-2**63, 2**63, 10**19, 2**64-1):
        for span in (0, 1, 2, 254, 255, 256, 257, 258):
            for offset in sorted({0, span//2, span}):
                lo = pivot - offset
                if lo < -2**63 or lo + span >= 2**64:
                    continue
                for kind in ('integer', 'dependent'):
                    yield dict(program=dict(kind=kind, lo=lo, hi=lo+span),
                               seed=1452454, budget=33)


if __name__ == '__main__':
    from reference import h
    sample = dict(hegeltest=h.__version__, libhegel=h._native.version(),
                  examples=[dict(case=case) for case in cases()])
    Path(sys.argv[1]).write_text(json.dumps(sample, indent=2) + '\n')
