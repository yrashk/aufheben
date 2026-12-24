"""Shrink a filtered dependent triple, then edit its predicate and recording suffix."""
import hashlib
import json

from affine_history import oracle_check, ref, run_campaign
from list_prefix import canonical
from oracle import record


def examples(seed):
    if not seed:
        return [dict(lo=-1,hi=0,target=0,divisor=2,seed=7,budget=1)]
    rows = []

    def draw(tc):
        anchor = (0, -2**63, 2**63, 2**127)[len(rows)]
        width = tc.draw(ref.g.sampled_from([2,3,4]))
        lo = anchor - tc.draw(ref.g.integers(1,width-1))
        hi = lo + width
        divisor = tc.draw(ref.g.sampled_from([2,3]))
        inner = seed ^ tc.draw(ref.g.integers(0,2**32-1))
        budget = tc.draw(ref.g.integers(3,8))
        p = dict(kind='dependent',lo=lo,hi=hi,multiple_of=divisor,suppress_filter=True)
        tc.assume(hi//divisor > (lo-1)//divisor)
        trace = ref.record(p,inner,budget=budget)['trace']
        prior = set()
        for i,e in enumerate(trace):
            a,b,x = e['draws']
            if e['verdict']=='pass' and x not in prior and i and a != x and a != b:
                if any(r['verdict']=='reject' for r in trace[:i]):
                    rows.append(dict(lo=lo,hi=hi,target=x,divisor=divisor,seed=inner,budget=budget))
                    return
            prior.add(x)
        tc.assume(False)

    ref.h.run(draw, seed=seed, test_cases=4, database=None, phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much])
    if len(rows)!=4:
        raise ValueError('missing dependent threshold')
    return rows


def history(lo,hi,target,divisor,seed,budget):
    base = dict(kind='dependent',lo=lo,hi=hi,multiple_of=divisor,suppress_filter=True)
    p = dict(base,fail_at=target,fail_through=target)
    passing = record(base,seed,budget)
    search = record(p,seed,budget)
    generated = [e for e in search['trace'] if e['phase']=='generate']
    prefix = passing['trace'][:len(generated)]
    if (len(generated)<2 or not any(e['verdict']=='reject' for e in generated)
            or generated[:-1]!=prefix[:-1] or generated[-1]!=dict(prefix[-1],verdict='fail')):
        raise ValueError('failure did not preserve filtered prefix')
    if target != max(lo,min(hi,0)) and not any(e['verdict']=='interrupted' for e in search['trace']):
        raise ValueError('did not probe a shortened triple')
    result = search['result']
    xs, blob = result['draws'], result['blob']
    if xs != [max(lo,min(hi,0)),target,target] or canonical(tuple(xs))!=blob:
        raise ValueError('wrong final dependent recording')
    yield 'filtered',dict(program=base,seed=seed,budget=budget),passing
    yield 'search',dict(program=p,seed=seed,budget=budget),search
    for name,delta,source in [('replay',0,blob),('repair',1,blob),
                              ('suffix',0,canonical((*xs,hi,lo))),('below',-1,blob)]:
        q = dict(p,fail_at=target+delta,fail_through=target+delta)
        oracle_check(q,seed,source,None if delta else xs)
        event = dict(search['trace'][-1],verdict='pass' if delta else 'fail')
        yield name,dict(program=q,op='replay',blob=source),dict(trace=[event],result=dict(blob=blob))


def campaign(seed, *, wire=True):
    rows = examples(seed)
    histories = [list(history(**r)) for r in rows]
    if wire:
        histories = [[(s,ref.encode(q),ref.encode(r)) for s,q,r in h] for h in histories]
    return rows,histories,hashlib.sha256(json.dumps(histories,sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign,1515101,__doc__)
