"""Move a dependent interval across a decimal boundary, then exclude its recorded choice."""
import hashlib
import json

from affine_history import oracle_check, ref, run_campaign
from list_prefix import canonical
from oracle import validate_dependent
from stacked_replay import compare_rows


def examples(seed, *, binary=False):
    if not seed:
        if binary:
            return [dict(center=2**1087-1,left=1,right=1,reverse=True,tail=[])]
        return [dict(center=0,left=1,right=1,reverse=True,tail=[])]
    rows = []

    def draw(tc):
        digits = (18,19,38,39,64,128,256,329)[len(rows)]
        sign = (-1 if len(rows)%2 else 1) * (-1 if seed%4==1 else 1)
        distance = tc.draw(ref.g.integers(1,255))
        padding = tc.draw(ref.g.integers(1,255))
        tail = tc.draw(ref.g.lists(ref.g.integers(-255,255),min_size=1,max_size=4))
        center = sign*10**digits
        if binary:
            width = (128,192,1088,2048)[len(rows)//2]
            center = sign * (1 << (width-1)) - int(sign>0)
        rows.append(dict(center=center,left=distance,right=padding,
                         reverse=tc.draw(ref.g.booleans()),tail=tail))

    ref.h.run(draw,seed=seed,test_cases=8,database=None,phases=[ref.h.Phase.generate])
    if len(rows)!=8:
        raise ValueError('missing decimal interval')
    return rows


def history(center,left,right,reverse,tail):
    x = center
    lo,hi = x-left,x+right
    p = dict(kind='dependent',lo=lo,hi=hi,fail_at=x,fail_through=x)

    def request(a,b,value,program=p):
        xs = [b,a,value] if reverse else [a,b,value]
        q = dict(op='replay',program=program,blob=canonical(tuple(xs+tail)))
        return q,xs

    def valid(a,b,value,program=p):
        q,xs = request(a,b,value,program)
        nodes = [dict(type='integer',value=v,was_forced=False,
                      constraints=dict(min_value=l,max_value=h,shrink_towards=0,weights=None))
                 for v,(l,h) in zip(xs,[(lo,hi),(lo,hi),(a,b)],strict=True)]
        verdict = 'fail' if program['fail_at']<=value<=program['fail_through'] else 'pass'
        oracle_check(program,0,q['blob'],xs if verdict=='fail' else None)
        event = dict(phase='final',verdict=verdict,draws=xs,choice_nodes=ref.encode(nodes))
        validate_dependent(program,event)
        return q,dict(trace=[event],result=dict(blob=canonical(tuple(xs))))

    yield 'interior',*valid(lo,hi,x)
    yield 'repair',*valid(lo,hi,x,dict(p,fail_at=x+1,fail_through=x+1))
    yield 'collapse',*valid(x,x,x)
    for step,a,b,y in [('below',x,hi,x-1),('above',lo,x,x+1),('singleton',x,x,x+1)]:
        q,xs = request(a,b,y)
        if not lo<=y<=hi or a<=y<=b:
            raise ValueError('expected stale third choice inside outer interval')
        yield step,q,dict(control=valid(a,b,x),prefix=xs[:2])


def campaign(seed, *, binary=False):
    rows = examples(seed,binary=binary)
    cases = [[(s,ref.encode(q),ref.encode(r)) for s,q,r in history(**row)] for row in rows]
    return rows,cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


def public(seed, subset=None, *, binary=False):
    requests,expected = [],{}
    for row in examples(seed,binary=binary):
        for step,q,r in history(**row):
            if subset and step!=subset:
                continue
            requests.append((step,q))
            if 'control' in r:
                prediction = dict(calls=[r['prefix']]*4,status='miss')
            else:
                n = 4 if step=='repair' else 1
                prediction = dict(calls=[r['trace'][0]['draws']]*n,status='miss' if n==4 else 'failure')
            expected[json.dumps(q,sort_keys=True)] = prediction
    if not requests:
        raise ValueError('unknown decimal subset')
    label = 'dependent-sign-public' if binary else 'dependent-decimal-public'
    return compare_rows(label,seed,requests,lambda q:expected[json.dumps(q,sort_keys=True)])


if __name__ == '__main__':
    run_campaign(campaign,1519101,__doc__)
