"""Move a copied integer across zero without changing the fresh sampling pool."""
import argparse
import json
from pathlib import Path

from boolean_blocks import g, h, observe

SUBSETS = ('positive', 'negative', 'reversed', 'nested')


def variants(a, b, width, p):
    # All three intervals avoid interior landmarks and have the same width.
    def integer(lo):
        return dict(kind='integer', lo=lo, hi=lo+width)

    def pair(*parts):
        return dict(kind='tuple', parts=list(parts))

    first = dict(kind='boolean') if p == .5 else dict(kind='weighted', p=p)
    second = dict(kind='weighted', p=p)
    left, right, below = integer(a), integer(b), integer(-b-width)
    yield 'positive', pair(pair(first, left), pair(second, right))
    yield 'negative', pair(pair(first, left), pair(second, below))
    yield 'reversed', pair(pair(left, first), pair(below, second))
    yield 'nested', pair(pair(first, pair(left, second)), pair(second, pair(below, first)))


def validate(pos, neg, width):
    """A changed first copy must reflect the destination's unit choice."""
    def values(nodes):
        return [n['value'] for n in nodes]

    def offset(nodes):
        return nodes[-1]['value'] - nodes[-1]['constraints']['min_value']

    for i, (a, b) in enumerate(zip(pos, neg, strict=True)):
        if i == 0:
            if offset(a) != 0 or offset(b) != width:
                raise ValueError('Incorrect simplest destination')
        elif i < 10:
            if values(a)[:3] != values(b)[:3] or offset(a) != offset(b):
                raise ValueError('Translation changed fresh sampling')
    a, b = pos[10], neg[10]
    if offset(a) == offset(b):
        return False
    if (values(a)[:3] != values(b)[:3] or offset(a) != 1 or offset(b) != width-1
            or a[0]['value'] != a[2]['value'] or values(a)[:2] != values(pos[9])[:2]):
        raise ValueError('Incorrect first copy across disjoint bounds')
    return True


def generate(seed, count):
    groups = {name: [] for name in SUBSETS}
    def body(tc):
        s = tc.draw(g.integers(0, 2**64-1)) ^ seed
        budget = tc.draw(g.sampled_from([11, 12, 16, 24, 32]))
        a = tc.draw(g.integers(33, 39))
        b = tc.draw(g.integers(65, 88))
        width = tc.draw(g.integers(3, 22))
        p = tc.draw(g.sampled_from([.5, .125, .875, 0., 1.]))
        traces = {}
        for name, program in variants(a, b, width, p):
            traces[name] = observe(program, s, budget)
            groups[name].append(dict(case=dict(program=program, seed=s, budget=budget)))
        visible = validate(traces['positive'], traces['negative'], width)
        for name in ('positive', 'negative'):
            groups[name][-1]['unit_at_11'] = visible
    h.run(body, seed=seed, test_cases=count, database=None, print_blob=False,
          phases=[h.Phase.generate])
    return {k: dict(seed=seed, count=count, examples=rows,
                    hegeltest=h.__version__, libhegel=h._native.version())
            for k, rows in groups.items()}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--seed', type=int, default=1467011)
    parser.add_argument('--count', type=int, default=32)
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    for name, data in generate(args.seed, args.count).items():
        (args.out / f'mixed-block-{name}.json').write_text(json.dumps(data, indent=2)+'\n')
