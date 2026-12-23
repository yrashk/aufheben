"""Locate the Boolean decision boundary for a generated seed and callback."""
import argparse
import json
import math
from pathlib import Path
import struct

from differential import g, h, oracle

TINY = math.nextafter(0., 1.)
SUBSETS = ('decision', 'endpoints', 'fair')


def schedules(seed, count):
    rows = []
    def generate(tc):
        s = tc.draw(g.integers(0, 2**64-1)) ^ seed
        budget = tc.draw(g.sampled_from([1, 2, 3, 4, 8, 16]))
        rows.append((s, budget))
    h.run(generate, seed=seed, test_cases=count, database=None, print_blob=False,
          phases=[h.Phase.generate])
    return rows


def boundary(seed, budget):
    """Search positive binary64 bit patterns, including the subnormal range."""
    def sample(bits):
        p = struct.unpack('>d', struct.pack('>Q', bits))[0]
        run = oracle.record(dict(kind='weighted', p=p), seed, budget)
        return run['trace'][-1]['draws'][0]
    left, right = 0, 0x3ff0000000000000
    while right-left > 1:
        mid = (left+right)//2
        if sample(mid):
            right = mid
        else:
            left = mid
    return [struct.unpack('>d', struct.pack('>Q', n))[0] for n in (left, right)]


def variants(seed, budget):
    low, high = boundary(seed, budget)
    if not 0 < low < high < 1 or math.nextafter(low, 1.) != high:
        raise ValueError('Need an interior adjacent pair')
    for name, ps in [('decision', (low, high)), ('endpoints', (0., TINY, math.nextafter(1., 0.), 1.)),
                     ('fair', (None, 0.5))]:
        for p in ps:
            program = dict(kind='boolean') if p is None else dict(kind='weighted', p=p)
            yield name, dict(program=program, seed=seed, budget=budget)


def validate(cases):
    """A single random word defines a monotone cut at every callback."""
    draws = {}
    decision = []
    for subset, case in cases:
        run = oracle.record(case['program'], case['seed'], case['budget'])
        p = case['program'].get('p', 0.5)
        seq = []
        for event in run['trace']:
            node, = event['choice_nodes']
            value, = event['draws']
            if node != dict(type='boolean', constraints=dict(p=p), value=value,
                            was_forced=p in (0., 1.)):
                raise ValueError('Incorrect Boolean constraints')
            seq.append(value)
        if len(seq) != case['budget'] or (p in draws and draws[p] != seq):
            raise ValueError('Fair Boolean or budget disagreement')
        draws[p] = seq
        if subset == 'decision':
            decision.append(seq[-1])
    if decision != [False, True]:
        raise ValueError('Expected exactly one decision change')
    rows = [draws[p] for p in sorted(draws)]
    for row in zip(*rows, strict=True):
        if row[0] or not row[-1] or tuple(sorted(row)) != row:
            raise ValueError('Non-monotone threshold')


def generate(seed, count):
    groups = {k: [] for k in SUBSETS}
    for s, budget in schedules(seed, count):
        cases = list(variants(s, budget))
        validate(cases)
        for name, case in cases:
            groups[name].append(dict(case=case))
    return {name: dict(seed=seed, count=count, examples=values,
                       hegeltest=h.__version__, libhegel=h._native.version())
            for name, values in groups.items()}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--seed', type=int, default=1464091)
    parser.add_argument('--count', type=int, default=16)
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    for key, report in generate(args.seed, args.count).items():
        (args.out / f'boolean-{key}.json').write_text(json.dumps(report, indent=2)+'\n')
