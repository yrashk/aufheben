"""Move an integer interval without crossing zero or any preferred landmark."""
import argparse
import json
from pathlib import Path

import oracle
from reference import encode, g, h


def offsets(program, history, budget):
    lo, hi = program['lo'], program['hi']
    rows = []
    if len(history) != budget:
        raise ValueError('missing callback')
    for event in history:
        draws = event['draws']
        intervals = [(lo, hi)]
        if program['kind'] == 'dependent':
            a, b, _ = draws
            intervals.extend([(lo, hi), (min(a, b), max(a, b))])
        expected = []
        for value, (low, high) in zip(draws, intervals, strict=True):
            if type(value) is not int or not low <= value <= high:
                raise ValueError('integer outside bounds')
            constraints = dict(min_value=low, max_value=high, weights=None, shrink_towards=0)
            expected.append(dict(type='integer', constraints=constraints, value=value, was_forced=False))
        if event['verdict'] != 'pass' or event['phase'] != 'generate' or event['choice_nodes'] != encode(expected):
            raise ValueError('changed integer tape')
        rows.append([v - lo for v in draws])
    return rows


def compare(near, far):
    if near != far:
        raise ValueError('translated offsets changed')


def generate(seed, count):
    groups = {}

    def draw(tc):
        bits = tc.draw(g.sampled_from([129, 160, 256, 512, 1024]))
        span = tc.draw(g.sampled_from([0, 1, 2, 255, 256, 257, 2**64-1, 2**127,
                                      2**128+1, (1 << bits) - 1]))
        negative = tc.draw(g.booleans())
        budget = tc.draw(g.sampled_from([1, 2, 10, 11, 31]))
        run_seed = tc.draw(g.integers(0, 2**64-1)) ^ seed
        for kind in ('integer', 'dependent'):
            traces = []
            for name, anchor in [('near', 1 << bits), ('far', 1 << (bits+129))]:
                lo = -anchor-span if negative else anchor
                program = dict(kind=kind, lo=lo, hi=lo+span)
                case = dict(program=program, seed=run_seed, budget=budget)
                history = oracle.record(program, run_seed, budget)['trace']
                traces.append(offsets(program, history, budget))
                groups.setdefault(f'{kind}-{name}', []).append(dict(case=case))
            compare(*traces)
    h.run(draw, seed=seed, test_cases=count, database=None, print_blob=False,
          phases=[h.Phase.generate], suppress_health_check=[h.HealthCheck.too_slow])
    return {name: dict(seed=seed, count=count, examples=rows, hegeltest=h.__version__,
                       libhegel=h._native.version()) for name, rows in groups.items()}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--seed', type=int, required=True)
    parser.add_argument('--count', type=int, required=True)
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    for name, report in generate(args.seed, args.count).items():
        (args.out / f'translate-{name}.json').write_text(json.dumps(report, indent=2)+'\n')
