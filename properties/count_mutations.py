"""Exercise the first copied length with fixed and length-dependent bounds."""
import json
from pathlib import Path

from differential import h


# Each pair selects a tenth callback [1, x] where x*x > hi. Copying x
# into the length immediately puts the original element out of range.
PIVOTS = [(2, 4), (3, 11), (4, 11), (5, 12), (7, 12), (8, 12),
          (10, 34), (16, 22), (32, 64)]


def cases():
    for hi, seed in PIVOTS:
        for sized in (True, False):
            p = dict(kind='counted', lo=0, hi=hi, sized=sized)
            for budget in (10, 11, 12):
                yield dict(program=p, seed=seed, budget=budget)


if __name__ == '__main__':
    report = dict(hegeltest=h.__version__, libhegel=h._native.version(),
                  examples=[dict(case=case) for case in cases()])
    path = Path(__file__).parent / 'reports/count-mutations.json'
    path.write_text(json.dumps(report, indent=2) + '\n')
