"""Compare budget prefixes around the first opportunity to copy a field."""
import json
from pathlib import Path
import sys

from conformance import difference
from oracle import record
from reference import h

BUDGETS = (1, 2, 9, 10, 11, 12, 31)


def validate(histories):
    full = histories[31]
    for budget in BUDGETS:
        # A one-case run skips the initial simplest example.
        expected = full[1:2] if budget == 1 else full[:budget]
        mismatch = difference(expected, histories[budget])
        if mismatch or len(histories[budget]) != budget:
            raise ValueError(('dependent budget prefix', budget, mismatch))
    a, b, _ = full[9]['draws']
    x, y, z = full[10]['draws']
    if a == b or x != y or x != z or x not in (a, b):
        raise ValueError('expected a collapsed endpoint interval')


def generate(source):
    rows = []
    for batch in source['batches']:
        for item in batch['inputs']:
            p, seed = item['program'], item['seed']
            full = record(p, seed, 31)['trace']
            a, b, _ = full[9]['draws']
            x, y, z = full[10]['draws']
            if a != b and x == y == z and x in (a, b):
                break
        else:
            raise ValueError(('missing collapse', batch['family']))
        runs = {n: record(p, seed, n)['trace'] for n in BUDGETS[:-1]}
        validate(dict(runs) | {31: full})
        for n in BUDGETS:
            rows.append(dict(family=batch['family'], case=dict(item, budget=n)))
    return dict(examples=rows, hegeltest=h.__version__, libhegel=h._native.version())


if __name__ == '__main__':
    source = Path(__file__).parent / 'reports/dependent-meetings.json'
    Path(sys.argv[1]).write_text(json.dumps(generate(json.loads(source.read_text())), indent=2)+'\n')
