"""Probe mixed primitive and public copy spans at the first mutation budget."""
import json
from pathlib import Path

from differential import h


def cases():
    for parent in ('bib', 'iibb', 'ibi', 'bibi'):
        steps = [['clone', 0]]
        steps.extend(['boolean' if tag=='b' else 'int', 0] for tag in parent)
        steps.append(['int', 1])
        p = dict(kind='streams', steps=steps, lo=0, hi=100)
        for seed in (1, 0, 2**64-1):
            for budget in (10, 11, 20):
                yield dict(program=p, seed=seed, budget=budget)


if __name__ == '__main__':
    report = dict(hegeltest=h.__version__, libhegel=h._native.version(),
                  examples=[dict(case=c) for c in cases()])
    Path('reports/stream-mutations.json').write_text(json.dumps(report, indent=2)+'\n')
