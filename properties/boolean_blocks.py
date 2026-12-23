"""Keep a Boolean tape's leaves fixed while changing its copyable spans."""
import argparse
import json
from pathlib import Path

from boolean_streams import g, h, oracle, TINY


def programs(tc):
    def product(parts):
        return dict(kind='tuple', parts=parts)

    def coin(p):
        return dict(kind='weighted', p=p)

    width = tc.draw(g.integers(2, 4))
    repeats = tc.draw(g.integers(2, 3))
    probabilities = [0., 1., .5, .125, .875, TINY]
    blocks = []
    for i in range(repeats):
        # A compatible first choice permits copies of the whole block.
        # The remaining constraints can differ at the destination.
        row = [dict(kind='boolean') if i == 0 else coin(.5)]
        for _ in range(width-1):
            row.append(coin(tc.draw(g.sampled_from(probabilities))))
        blocks.append(row)
    return dict(flat=product(sum(blocks, [])),
                grouped=product([product(row) for row in blocks]),
                nested=product([product([row[0], product(row[1:])]) for row in blocks]))


def observe(program, seed, budget):
    run = oracle.record(program, seed, budget)
    return [event['choice_nodes'] for event in run['trace']]


def generate(seed, count, *, long=False):
    groups = {name: [] for name in ('flat', 'grouped', 'nested')}

    def body(tc):
        s = tc.draw(g.integers(0, 2**64-1)) ^ seed
        budget = tc.draw(g.sampled_from([33, 48, 64] if long else [11, 12, 16, 24, 32]))
        for name, program in programs(tc).items():
            nodes = observe(program, s, budget)
            for stop in (10, 11):
                if nodes[:stop] != observe(program, s, stop):
                    raise ValueError('Increasing the budget changed a completed prefix')
            if name == 'flat':
                flat = nodes
            if nodes[:10] != flat[:10]:
                raise ValueError('Grouping changed fresh draws')
            first = next((i for i, (a, b) in enumerate(zip(flat, nodes, strict=True), 1)
                          if a != b), None)
            case = dict(program=program, seed=s, budget=budget)
            groups[name].append(dict(case=case, first_difference_from_flat=first))
    h.run(body, seed=seed, test_cases=count, database=None, print_blob=False,
          phases=[h.Phase.generate])
    return {k: dict(seed=seed, count=count, examples=rows,
                    hegeltest=h.__version__, libhegel=h._native.version())
            for k, rows in groups.items()}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--seed', type=int, default=1465921)
    parser.add_argument('--count', type=int, default=32)
    parser.add_argument('--out', type=Path, required=True)
    parser.add_argument('--long', action='store_true', help='Use budgets 33, 48 and 64')
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    prefix = 'boolean-long' if args.long else 'boolean-block'
    for name, data in generate(args.seed, args.count, long=args.long).items():
        (args.out / f'{prefix}-{name}.json').write_text(json.dumps(data, indent=2)+'\n')
