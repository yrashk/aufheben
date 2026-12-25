"""Distinguish failing midpoint probes from accepted subnormal improvements."""
import hashlib
import json

from affine_history import run_campaign
from float_verdict import check, word
import oracle
import reference as ref

TINY = 2.**-149
STEPS = 'single simple relax retain exclude fresh'.split()


def probes(power, negative, budget, seed):
    t = -TINY if negative else TINY
    k = 1 << power
    near,far = k*t,(k+1)*t
    lo,hi = sorted((near,far))
    p = dict(kind='float',width=32,lo=lo,hi=hi,fail_at=near,fail_through=near)
    winner = None
    for name,count,relax in [('single',1,False),('simple',budget,False),('relax',1,True)]:
        spec = dict(p,fail_at=lo,fail_through=hi) if relax else p
        run = oracle.record(spec,0,count)
        attempts = [e for e in run['trace'] if e['phase']=='shrink']
        # The first two higher magnitudes in reversed fraction order
        # are 1.5 and 1.25 times the power of two. Filter by the domain.
        expected = [(near,near,'fail',True)] if count==1 else []
        if k<=4:
            expected.append((far,far,'fail' if relax else 'pass',False))
        if k==2:
            expected.append((2.5*t,near,'fail',False))
        actual = [(e['choice_nodes'][0]['value'],e['draws'][0],e['verdict'],e['accepted'])
                  for e in attempts]
        if actual!=[(x,oracle.portable(y),v,a) for x,y,v,a in expected]:
            raise ValueError(('changed subnormal order',spec,actual))
        result = run['result']
        if result.get('draws')!=[oracle.portable(near)] or (winner is not None and result['blob']!=winner):
            raise ValueError(('wrong subnormal winner',result))
        winner = result['blob']
        yield name,dict(program=spec,seed=0,budget=count),ref.encode(run)
    for name,target,fails in [('retain',near,True),('exclude',far,False)]:
        step = check(name,(word(near),32,word(near),lo,hi),target,target,fails)
        if step[1]['blob']!=winner:
            raise ValueError('winner tape drift')
        yield step
    yield 'fresh',dict(program=p,seed=seed,budget=budget),ref.encode(oracle.record(p,seed,budget))


def campaign(seed):
    rows = []
    def draw(tc):
        rows.append(dict(power=tc.draw(ref.g.sampled_from([1,2,3,12,22])),
                         negative=tc.draw(ref.g.booleans()),
                         budget=tc.draw(ref.g.sampled_from([2,3,9,10,11,32])),
                         seed=tc.draw(ref.g.integers(0,2**63-1))))
    ref.h.run(draw,seed=seed,test_cases=12,phases=[ref.h.Phase.generate],database=None)
    if len(rows)!=12:
        raise ValueError('incomplete subnormal histories')
    cases = [list(probes(**row)) for row in rows]
    return rows,cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


if __name__=='__main__':
    run_campaign(campaign,1609101,__doc__)
