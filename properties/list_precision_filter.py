"""Recheck every matrix list precision shape under two sum predicates."""
import hashlib
import json
from pathlib import Path

from affine_history import ref, run_campaign
from list_schedule import validate


def campaign(seed):
    matrix = json.loads((Path(__file__).parent / 'reports/matrix.json').read_text())
    cases, rows = [], []
    for i, row in enumerate(matrix['inputs']):
        if row['family'] != 'list-precision':
            continue
        rows.append(dict(index=i, **row))
        raw = row['seed']
        inner = int(raw[1]) if isinstance(raw, list) else raw
        history = []
        for divisor in (1, 3):
            p = dict(row['program'], multiple_of=divisor)
            result = ref.record(p, inner ^ seed, budget=11)
            validate(p, result['trace'], 11)
            request = dict(program=p, seed=ref.encode(inner ^ seed), budget=11)
            history.append(('accept' if divisor == 1 else 'thirds', request, result))
        cases.append(history)
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 0, __doc__)
