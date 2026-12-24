"""Change a signed zero ceiling without changing the minimal failing negative fraction."""
import hashlib
import json

from affine_history import run_campaign
from float_verdict import check, word
import oracle
import reference as ref


def probes(width, power, eighths, budget, seed):
    unit = 2.**-power
    lo = -unit*eighths/8
    tiny = 2.**(-149 if width == 32 else -1074)
    tail = [x for x in (-1.5*unit,-1.25*unit) if x >= lo]
    winner = None
    for name,hi in [('positive',0.),('negative',-0.)]:
        p = dict(kind='float',width=width,lo=lo,hi=hi,fail_at=lo,fail_through=-tiny)
        run = oracle.record(p,0,budget)
        attempts = [e for e in run['trace'] if e['phase']=='shrink']
        values = [hi,-unit] + ([-0.] if name=='positive' else []) + tail
        expected = [([oracle.portable(x)],'pass' if x==0 else 'fail',x==-unit) for x in values]
        if [(e['draws'],e['verdict'],e['accepted']) for e in attempts] != expected:
            raise ValueError(('signed zero schedule changed',p,attempts))
        if run['result']['draws'] != [oracle.portable(-unit)]:
            raise ValueError('incorrect negative winner')
        blob = run['result']['blob']
        if winner is not None and winner != blob:
            raise ValueError('ceiling sign changed winner')
        winner = blob
        yield name,dict(program=p,seed=0,budget=budget),ref.encode(run)
        field = (word(-unit),width,word(-unit),lo,hi)
        for suffix,top,fails in [('retain',-unit,True),('exclude',-1.25*unit,False)]:
            step = check(name+'-'+suffix,field,lo,top,fails)
            if step[1]['blob'] != blob:
                raise ValueError('wrong consumed tape')
            yield step

    yield 'fresh',dict(program=p,seed=seed,budget=budget),ref.encode(oracle.record(p,seed,budget))


def campaign(seed):
    rows = []
    def draw(tc):
        rows.append(dict(width=tc.draw(ref.g.sampled_from([32,64])),
                         power=tc.draw(ref.g.integers(1,120)),
                         eighths=tc.draw(ref.g.integers(10,15)),
                         budget=tc.draw(ref.g.sampled_from([2,3,8,11,32])),
                         seed=tc.draw(ref.g.integers(0,2**63-1))))
    ref.h.run(draw,seed=seed,test_cases=12,phases=[ref.h.Phase.generate],database=None)
    cases = [list(probes(**row)) for row in rows]
    return rows,cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign,1594101,__doc__)
