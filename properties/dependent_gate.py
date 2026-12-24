"""Replay a dependent integer across parity, divisibility and assertion edits."""
import hashlib
import json

from affine_history import ref, run_campaign
from list_prefix import canonical
from oracle import validate_dependent
from stacked_replay import compare_rows


def examples(seed):
    if seed == 0:
        return [dict(odd=-3, divisor=3, reverse=True, padding=0, tail=[])]
    rows = []

    def draw(tc):
        anchor = (0, -2**63, 2**63, -2**127, 2**127, 2**192)[len(rows)]
        d = tc.draw(ref.g.sampled_from([3,5,7,11]))
        odd = d*(2*(anchor//(2*d)+tc.draw(ref.g.integers(-8,8)))+1)
        tail = tc.draw(ref.g.lists(ref.g.integers(-256,256),min_size=1,max_size=4))
        rows.append(dict(odd=odd,divisor=d,reverse=tc.draw(ref.g.booleans()),
                         padding=tc.draw(ref.g.integers(0,9)),tail=tail))

    ref.h.run(draw,seed=seed,test_cases=6,database=None,phases=[ref.h.Phase.generate])
    if len(rows)!=6:
        raise ValueError('missing gate history')
    return rows


def history(odd, divisor, reverse, padding, tail, *, wide=False):
    both = odd+divisor
    even = odd+1
    if odd%2!=1 or odd%divisor or not even%divisor or both%(2*divisor):
        raise ValueError('filters are not independent')
    endpoints = [odd,both]
    if reverse:
        endpoints.reverse()
    lo,hi = odd-padding,both+padding
    checks = [
        ('odd',odd,False,divisor,odd,'fail'),
        ('parity',odd,True,divisor,odd,'reject'),
        ('even',even,True,1,even,'fail'),
        ('divisor',even,True,divisor,even,'reject'),
        ('joint',both,True,divisor,both,'fail'),
        ('repair',both,True,divisor,both-1,'pass'),
        ('outside',odd,True,divisor,odd+1,'reject'),
    ]
    if wide:
        if odd%(divisor+2)==0:
            raise ValueError('changed divisor still divides')
        checks.append(('retune',odd,False,divisor+2,odd,'reject'))
    for step,x,parity,d,point,verdict in checks:
        p = dict(kind='dependent',lo=lo,hi=hi,even_only=parity,multiple_of=d,
                 fail_at=point,fail_through=point)
        xs = [*endpoints,x]
        req = dict(op='replay',program=p,blob=canonical(tuple(xs+tail)),observe_rejection=True)
        bounds = [(lo,hi),(lo,hi),(odd,both)]
        nodes = [dict(type='integer',value=value,was_forced=False,
                      constraints=dict(min_value=a,max_value=b,shrink_towards=0,weights=None))
                 for value,(a,b) in zip(xs,bounds,strict=True)]
        event = dict(phase='final',verdict=verdict,draws=xs,choice_nodes=ref.encode(nodes))
        validate_dependent(p,event)
        yield step,req,dict(trace=[event],result=dict(blob=canonical(tuple(xs))))


def campaign(seed, *, profile=None):
    rows = (profile or examples)(seed)
    cases = [[(s,ref.encode(q),ref.encode(r)) for s,q,r in history(**row,wide=profile is not None)] for row in rows]
    return rows,cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


def public(seed,subset=None, *, profile=None):
    requests,expected = [],{}
    for row in (profile or examples)(seed):
        for step,q,r in history(**row,wide=profile is not None):
            if subset and step!=subset:
                continue
            requests.append((step,q))
            event = r['trace'][0]
            verdict = event['verdict']
            n = 1 if verdict=='fail' else 4
            expected[json.dumps(q,sort_keys=True)] = dict(calls=[event['draws']]*n,
                reached_assertion=[verdict!='reject']*n,status='failure' if n==1 else 'miss')
    if not requests:
        raise ValueError('unknown gate subset')
    law = 'dependent-modulus-public' if profile else 'dependent-gate-public'
    return compare_rows(law,seed,requests,lambda q:expected[json.dumps(q,sort_keys=True)])


if __name__ == '__main__':
    run_campaign(campaign,1516101,__doc__)
