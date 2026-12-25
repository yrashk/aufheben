"""Check raw subnormal improvements at and below the pinned shrink limit."""
import hashlib
import json

from affine_history import run_campaign
from float_verdict import check, word
from subnormal_shrink import TINY
import oracle
import reference as ref

STEPS = 'limit limit-wide limit-restore shorter shorter-wide shorter-restore'.split()


def campaign(seed):
    if seed not in (1609101,1609259):
        raise ValueError('use a recorded boundary seed')
    rows,cases = [],[]
    second = seed==1609259
    history = []
    for name,a,b,x,inner,budget,count,accepted in [
            ('limit',-2 if second else 1,-1 if second else 2,-1 if second else 1,
             0,2 if second else 1,2689,500),
            ('shorter',2,5,5,0 if second else 8,10 if second else 1,
             141 if second else 112,66 if second else 51)]:
        lo,hi,target = a*TINY,b*TINY,x*TINY
        p = dict(kind='float',width=32,lo=lo,hi=hi,fail_at=target,fail_through=target)
        req = dict(program=p,seed=inner,budget=budget)
        run = oracle.record(p,inner,budget)
        attempts = [e for e in run['trace'] if e['phase']=='shrink']
        winners = [e for e in attempts if e['accepted']]
        final = run['trace'][-1]
        raw = final['choice_nodes'][0]['value']
        if (len(attempts)!=count or len(winners)!=accepted or raw==target
                or final['draws']!=[oracle.portable(target)] or final['phase']!='final'
                or winners[-1]['choice_nodes']!=final['choice_nodes']
                or any(e['draws']!=final['draws'] or e['verdict']!='fail' for e in winners)):
            raise ValueError(('subnormal progress changed',req))
        if name=='limit' and attempts[-1]!=winners[-1]:
            raise ValueError('continued after improvement limit')
        rows.append(dict(req,attempts=count,accepted=accepted,blob=run['result']['blob']))
        history.append((name,req,ref.encode(run)))
        for suffix,bound,fails in [('wide',target,False),('restore',raw,True)]:
            step = check(name+'-'+suffix,(word(raw),64,word(raw),lo,hi),bound,bound,fails)
            if step[1]['blob']!=run['result']['blob']:
                raise ValueError('winner changed in replay')
            history.append(step)
    cases.append(history)
    return rows,cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


if __name__=='__main__':
    run_campaign(campaign,1609101,__doc__)
