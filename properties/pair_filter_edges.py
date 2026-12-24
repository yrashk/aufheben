"""Open or close one endpoint of a signed failure window between multiples."""
import hashlib
import json

from affine_history import ref, run_campaign
from oracle import validate_sequence


def probes(divisor, index, seed, budget):
    left = divisor*index
    right = left+divisor
    for step, lo, hi in [('inside', left+1, right-1), ('left', left, right-1),
                         ('right', left+1, right)]:
        p = dict(kind='list', minimum=1, maximum=3, lo=-6, hi=6, multiple_of=divisor,
                 fail_at=lo, fail_through=hi)
        run = ref.record(p, seed, budget=budget)
        validate_sequence(p, run)
        for event in run['trace']:
            if event['verdict'] == 'interrupted':
                continue
            total = sum(event['draws'][0])
            verdict = 'reject' if total % divisor else 'fail' if lo <= total <= hi else 'pass'
            if event['verdict'] != verdict:
                raise ValueError('incorrect endpoint or rejection order')
        if step == 'inside' and run['result']['status'] != 'pass':
            raise ValueError('unexpected failure between multiples')
        yield step, dict(program=p, seed=seed, budget=budget), run


def campaign(seed):
    rows = [dict(divisor=d, index=k, seed=seed, budget=10)
            for d in (2, 3, 5, 7) for k in (-2, -1, 0, 1)]
    cases = [list(probes(**row)) for row in rows]
    for i in (1, 2):
        if not any(h[i][2]['result']['status'] == 'fail' for h in cases):
            raise ValueError('missing endpoint failure')
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 0, __doc__)
