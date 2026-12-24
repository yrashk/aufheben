"""Distinguish duplicate proposals from fresh repeated lists across the tenth valid case."""
import hashlib
import json

from affine_history import ref, run_campaign
from list_schedule import validate
from stacked_replay import compare_rows


def probes(lo, n, seed, budget, **_):
    p = dict(kind='list',lo=lo,hi=lo+1,minimum=n,maximum=n,multiple_of=2 if n==2 else 1)
    for step,b in [('single',1),('ten',10),('next',11),('extend',budget),('shadow',budget)]:
        program = dict(p,multiple_of=n*max(abs(lo),abs(lo+1))+1) if step=='shadow' else p
        r = ref.record(program,seed,budget=b)
        expected = dict(status='health_check',check='filter_too_much') if step=='shadow' else dict(status='pass')
        if r['result'] != expected:
            raise ValueError('wrong generation status')
        validate(program,r['trace'],b,expected_valid=0 if step=='shadow' else b)
        yield ('pair-' if n==2 else 'four-')+step,dict(program=program,seed=seed,budget=b),r


def reached(row):
    single,ten,nxt,long,shadow = [r['trace'] for _,_,r in probes(**row)]
    def draws(t):
        return [x['draws'][0] for x in t]
    if len(shadow)!=50 or ten!=nxt[:len(ten)] or nxt!=long[:len(nxt)]:
        raise ValueError('changed generation prefix')
    if len(ten)>=50 or draws(ten)!=draws(shadow[:len(ten)]):
        return False
    if single!=ten[1:len(single)+1]:
        return False
    if row['n']==2:
        # A valid pair has equal values. Every copy is a cache hit.
        return (len(single)>1 and len(nxt)>len(ten)+1 and
                draws(nxt)[len(ten)]!=draws(shadow)[len(ten)])
    xs = draws(long)
    def distance(x,y):
        return sum(i!=j for i,j in zip(x,y,strict=True))
    a,b,c,d = xs[9:13]
    return (b not in xs[:10] and c not in xs[:11] and
            distance(a,b)==distance(a,c)==1 and distance(b,c)==2 and
            d in (b,c) and b!=draws(shadow)[10])


def examples(seed):
    if not seed:
        return [dict(lo=2**62,n=n,seed=s,budget=15) for n,s in [(2,1),(4,0)]]
    rows = []
    def draw(tc):
        n = 2 if len(rows)%2==0 else 4
        base = tc.draw(ref.g.sampled_from([2**53,2**62,2**63-2]))
        lo = base if len(rows)<2 else -base-1
        inner = tc.draw(ref.g.integers(0,2**32-1))
        budget = tc.draw(ref.g.integers(13,21))
        row = dict(lo=lo,n=n,seed=inner,budget=budget)
        tc.assume(reached(row))
        rows.append(row)
    ref.h.run(draw,seed=seed,test_cases=4,database=None,phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much,ref.h.HealthCheck.too_slow])
    if len(rows)!=4:
        raise ValueError('missing generated shapes')
    return rows


def campaign(seed):
    rows = examples(seed)
    cases = [[(s,ref.encode(q),ref.encode(r)) for s,q,r in probes(**row)] for row in rows]
    cases = [a+b for a,b in zip(cases[::2],cases[1::2],strict=True)]
    return rows,cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


def public(seed,subset=None):
    requests,expected = [],{}
    for row in examples(seed):
        for step,q,r in probes(**row):
            if subset and step!=subset:
                continue
            q = dict(q,observe_rejection=True)
            requests.append((step,q))
            expected[json.dumps(q,sort_keys=True)] = dict(calls=[e['draws'] for e in r['trace']],
                reached_assertion=[e['verdict']=='pass' for e in r['trace']],
                status='filter_too_much' if step.endswith('-shadow') else 'returned')
    if not requests:
        raise ValueError('unknown copy budget subset')
    return compare_rows('list-copy-budget-public',seed,requests,lambda q:expected[json.dumps(q,sort_keys=True)])


if __name__=='__main__':
    run_campaign(campaign,1528101,__doc__)
