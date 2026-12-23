"""A pinned zero in one position must not hide a neighbor of the other."""
import json
from pathlib import Path

from differential import h


def cases():
    for cap in (1, 7, 128):
        for a, b in ((0, cap), (cap, 0)):
            for depth in (1, 2):
                steps = [['clone', i] for i in range(depth)]
                steps.extend([['int', depth], ['int', depth, 0, b]])
                for seed in (0, 1, 2**64-1):
                    p = dict(kind='streams', steps=steps, lo=0, hi=a,
                             shrink=True, fail_at=0)
                    yield dict(program=p, seed=seed, budget=1)


if __name__ == '__main__':
    report = dict(hegeltest=h.__version__, libhegel=h._native.version(),
                  examples=[dict(case=c) for c in cases()])
    path = Path(__file__).parent / 'reports/child-limits.json'
    path.write_text(json.dumps(report, indent=2) + '\n')
