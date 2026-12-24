"""Switch the divisor on a fixed list from one beyond its magnitude to the exact magnitude."""
import hashlib
import json

from affine_history import ref, run_campaign
from list_exhaustion import probes
from stacked_replay import compare_rows


def examples(seed):
    rows = []

    def draw(tc):
        n = (2,3,4,7)[len(rows)]
        sign = (-1 if n%2 else 1)*(-1 if seed%4==1 else 1)
        delta = tc.draw(ref.g.integers(0,127))
        x = sign*(2**62 + (0 if n==4 else delta))
        rows.append(dict(minimum=n,maximum=n,lo=x,hi=x,release=abs(n*x),
                         seed=tc.draw(ref.g.integers(0,2**32-1)),
                         budget=tc.draw(ref.g.integers(1,15))))

    ref.h.run(draw,seed=seed,test_cases=4,database=None,phases=[ref.h.Phase.generate])
    if len(rows)!=4:
        raise ValueError('missing exact sum histories')
    return rows


def campaign(seed):
    rows = examples(seed)
    cases = [[(s,ref.encode(q),ref.encode(r)) for s,q,r in probes(**row)] for row in rows]
    return rows,cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


def public(seed,subset=None):
    requests,expected = [],{}
    for row in examples(seed):
        for step,q,r in probes(**row):
            if subset and step!=subset:
                continue
            q = dict(q,observe_rejection=True)
            requests.append((step,q))
            status = dict(health='filter_too_much',exhaust='unsatisfiable',release='returned')[step]
            calls = [e['draws'] for e in r['trace']]
            expected[json.dumps(q,sort_keys=True)] = dict(calls=calls,status=status,
                reached_assertion=[step=='release']*len(calls))
    if not requests:
        raise ValueError('unknown budget subset')
    return compare_rows('list-total-budget-public',seed,requests,lambda q:expected[json.dumps(q,sort_keys=True)])


if __name__ == '__main__':
    run_campaign(campaign,1526101,__doc__)
