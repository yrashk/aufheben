"""Probe the switch between pooled and separate integer landmarks."""
import json
from pathlib import Path
import sys


def cases():
    # 2**31 - 1 and -2**31 belong to the special set as well as the
    # diffuse landmarks. Include them both as endpoints and interior draws.
    for x in (2**31 - 1, -(2**31)):
        for span in (2, 3, 4, 127, 128, 254, 255, 256, 257):
            for offset in sorted({0, 1, span // 2, span - 1, span}):
                lo = x - offset
                yield dict(program=dict(kind='integer', lo=lo, hi=lo+span),
                           seed=1452357, budget=64)


if __name__ == '__main__':
    from reference import h
    report = dict(hegeltest=h.__version__, libhegel=h._native.version(),
                  examples=[dict(case=case) for case in cases()])
    Path(sys.argv[1]).write_text(json.dumps(report, indent=2, allow_nan=False) + '\n')
