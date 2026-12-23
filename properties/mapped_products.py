"""Separate copying raw integer choices from mapping the callback fields."""
import argparse
import json
from pathlib import Path

from boolean_blocks import g, h, oracle

SUBSETS = ('bare', 'identity', 'mapped', 'constant')


def variants(tc):
    def pair(*fields):
        return dict(kind='tuple', parts=list(fields))

    lo = tc.draw(g.integers(-12, 0))
    hi = lo + tc.draw(g.sampled_from([2, 3, 5, 18, 64, 255]))
    a = tc.draw(g.integers(1, 5))
    b = tc.draw(g.integers(-10, 10))
    plain = dict(kind='integer', lo=lo, hi=hi)
    flag = dict(kind='weighted', p=tc.draw(g.sampled_from([.5, 0., 1., .125])))
    shape = tc.draw(g.sampled_from(['flat', 'nested', 'mixed']))
    for name in SUBSETS:
        def field(scale, offset):
            if name == 'bare':
                return plain
            if name == 'identity':
                scale, offset = 1, 0
            if name == 'constant':
                scale = 0
            return dict(plain, kind='affine', scale=scale, offset=offset)

        left, right = field(a, b), field(-a, b+1)
        if shape == 'flat':
            yield name, pair(left, plain, right, plain)
        elif shape == 'nested':
            yield name, pair(pair(left, plain), pair(right, plain))
        else:
            yield name, pair(pair(flag, pair(left, plain)), pair(flag, pair(right, plain)))


def project(program, nodes):
    if program['kind'] == 'tuple':
        return tuple(project(part, nodes) for part in program['parts'])
    node = next(nodes, None)
    flag = program['kind'] == 'weighted'
    if (not node or node['type'] != ('boolean' if flag else 'integer')
            or type(node['value']) is not (bool if flag else int)):
        raise ValueError('missing or mistyped raw choice')
    x = node['value']
    if not flag and not program['lo'] <= x <= program['hi']:
        raise ValueError('raw integer outside its bounds')
    return program.get('scale', 1)*x + program.get('offset', 0) if program['kind'] == 'affine' else x


def validate(program, trace):
    for row in trace:
        nodes = iter(row['choice_nodes'])
        expected = project(program, nodes)
        if list(nodes) or json.dumps(row['draws']) != json.dumps([expected]):
            raise ValueError('callback projection differs from its own raw choices')
    return [row['choice_nodes'] for row in trace]


def generate(seed, count):
    groups = {name: [] for name in SUBSETS}

    def body(tc):
        s = tc.draw(g.integers(0, 2**64-1)) ^ seed
        budget = tc.draw(g.sampled_from([11, 12, 16, 24, 32]))
        tapes = {}
        for name, program in variants(tc):
            trace = oracle.record(program, s, budget)['trace']
            if len(trace) != budget:
                raise ValueError('missing callback')
            tapes[name] = validate(program, trace)
            groups[name].append(dict(case=dict(program=program, seed=s, budget=budget)))
        if tapes['identity'] != tapes['mapped'] or tapes['identity'] != tapes['constant']:
            raise ValueError('changing a map altered the choice history')
        first = next((i for i, (x, y) in enumerate(zip(tapes['bare'], tapes['identity']), 1) if x != y), None)
        if first is not None and first <= 10:
            raise ValueError('map wrapper changed fresh draws')
        groups['identity'][-1]['first_change'] = first

    h.run(body, seed=seed, test_cases=count, database=None, print_blob=False, phases=[h.Phase.generate])
    return {name: dict(seed=seed, count=count, examples=rows,
                       hegeltest=h.__version__, libhegel=h._native.version())
            for name, rows in groups.items()}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--seed', type=int, default=1473031)
    parser.add_argument('--count', type=int, default=24)
    parser.add_argument('--out', type=Path, required=True)
    parser.add_argument('--prefix', default='mapped-first')
    args = parser.parse_args()
    args.out.mkdir(exist_ok=True, parents=True)
    for name, data in generate(args.seed, args.count).items():
        (args.out / f'{args.prefix}-{name}.json').write_text(json.dumps(data, indent=2)+'\n')
