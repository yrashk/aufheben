"""Preserve odd integers from the inverse CDF through dependent draws and filters."""
import hashlib
import json

from affine_history import oracle_check, ref, run_campaign
from list_prefix import canonical
from oracle import record


def bounds(sign,left,right):
    return sorted((sign*(2**52+left),sign*(2**53-1-right)))


def examples(seed):
    if not seed:
        return [dict(sign=s,left=0,right=0,seed=0,budget=11) for s in (1,-1)]
    rows = []

    def draw(tc):
        sign = (1,-1)[len(rows)%2]
        left = tc.draw(ref.g.integers(0,2**45))
        right = tc.draw(ref.g.integers(0,2**45))
        lo,hi = bounds(sign,left,right)
        inner = seed ^ tc.draw(ref.g.integers(0,2**32-1))
        budget = tc.draw(ref.g.integers(11,16))
        p = dict(kind='dependent',lo=lo,hi=hi)
        a,b,x = ref.record(p,inner,budget=1)['trace'][0]['draws']
        tc.assume(lo+1 < min(a,b) < x < max(a,b) < hi-1 and x%2 and (a%2 or b%2))
        tc.assume(all(r['seed']!=inner for r in rows))
        rows.append(dict(sign=sign,left=left,right=right,seed=inner,budget=budget))

    ref.h.run(draw,seed=seed,test_cases=4,database=None,phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much])
    if len(rows)!=4:
        raise ValueError('missing odd dependent choices')
    return rows


def history(sign,left,right,seed,budget):
    lo,hi = bounds(sign,left,right)
    p = dict(kind='dependent',lo=lo,hi=hi)
    base = record(p,seed,1)
    first = base['trace'][0]
    a,b,x = first['draws']
    if not (lo+1 < min(a,b) < x < max(a,b) < hi-1 and x%2 and (a%2 or b%2)):
        raise ValueError('expected interior odd draws')
    if any(int(float(v))!=v for v in (a,b,x)):
        raise ValueError('inexact binary64 conversion')
    yield 'single',dict(program=p,seed=seed,budget=1),base
    scheduled = record(p,seed,budget)
    if scheduled['trace'][0]['draws']!=[min((lo,hi),key=abs)]*3 or scheduled['trace'][1]!=first:
        raise ValueError('missing initial simplest example or moved random draw')
    yield 'scheduled',dict(program=p,seed=seed,budget=budget),scheduled
    filtered = dict(p,even_only=True,suppress_filter=True)
    run = record(filtered,seed,budget)
    if run['trace'][1]!=dict(first,verdict='reject') or sum(e['verdict']=='pass' for e in run['trace'])!=budget:
        raise ValueError('parity did not change the verdict')
    yield 'filtered',dict(program=filtered,seed=seed,budget=budget),run
    blob = canonical((a,b,x))
    for step,point in [('replay',x),('repair',x+1)]:
        edited = dict(p,fail_at=point,fail_through=point)
        oracle_check(edited,seed,blob,[a,b,x] if x==point else None)
        final = dict(first,phase='final',verdict='fail' if x==point else 'pass')
        yield step,dict(op='replay',program=edited,blob=blob),dict(trace=[final],result=dict(blob=blob))


def campaign(seed):
    rows = examples(seed)
    cases = [[(s,ref.encode(q),ref.encode(r)) for s,q,r in history(**row)] for row in rows]
    return rows,cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign,1518101,__doc__)
