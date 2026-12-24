"""Transfer pairs of wide raw choices across different affine maps and forced flags."""
import hashlib
import json

from affine_history import ref, run_campaign
from diffuse_copy_public import public_values
from diffuse_tuple import product
from forced_product import replay
from mapped_products import validate


def program(lo, width, scale, depth, identity=False):
    def block(sign):
        def field(k):
            return dict(kind='affine',lo=lo,hi=lo+width,
                        scale=1 if identity else k,offset=0 if identity else sign-k*lo)
        flag = dict(kind='weighted', p=float(sign > 0))
        a, b = field(sign*scale),field(-sign*(scale+1))
        if depth:
            return product(product(a,flag),b)
        return product(a,flag,b)
    return product(block(1),block(-1))


def raw(e):
    return [public_values(n['value']) for n in e['choice_nodes']]


def copied(trace):
    a,t,b,c,f,d = raw(trace[9])
    after = raw(trace[10])
    return (a != c and b != d and t is True and f is False and
            after in ([a,t,b,a,f,b], [c,t,d,c,f,d]))


def examples(seed):
    rows = []
    def draw(tc):
        i = len(rows)
        bits = (62,63,64,127,191,255,511,1024)[i//2]
        width = tc.draw(ref.g.sampled_from([31,255,256,257,65537]))
        sign = (-1,1)[i%2]
        lo = sign*(2**bits + tc.draw(ref.g.integers(1,10000))) - (width if sign < 0 else 0)
        inner = tc.draw(ref.g.integers(0,2**32-1)) ^ seed
        scale = tc.draw(ref.g.sampled_from([3,7,2**129+1]))
        depth = tc.draw(ref.g.booleans())
        budget = tc.draw(ref.g.integers(12,21))
        p = program(lo,width,scale,depth)
        trace = ref.record(p,inner,budget=11)['trace']
        tc.assume(copied(trace))
        rows.append(dict(lo=lo,width=width,scale=scale,depth=depth,seed=inner,budget=budget))
    ref.h.run(draw, seed=seed, test_cases=16, database=None, phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much])
    if len(rows)!=16:
        raise ValueError('missing signed width')
    return rows


def history(lo,width,scale,depth,seed,budget):
    tapes = None
    for name in ('identity','mapped'):
        p = program(lo,width,scale,depth,identity=name=='identity')
        run = ref.record(p,seed,budget=budget)
        trace = run['trace']
        if len(trace)!=budget or not copied(trace):
            raise ValueError('missing full pair transfer')
        nodes = validate(p,public_values(trace))
        for choices in nodes:
            if [n['was_forced'] for n in choices] != [False,True,False]*2:
                raise ValueError('wrong forced slots')
        if tapes is not None and nodes != tapes:
            raise ValueError('changing units changed raw copy')
        tapes = nodes
        yield name, dict(program=p,seed=seed,budget=budget),run
    short = ref.record(p,seed,budget=10)
    if short['trace']!=trace[:10]:
        raise ValueError('early copy')
    yield 'short',dict(program=p,seed=seed,budget=10),short
    event = trace[10]
    value, = event['draws']
    left, right = value
    raised = (left, right[:-1]+(right[-1]+1,))
    for name, q, verdict in [('replay',dict(p,fail_at=value),'fail'),
                             ('repair',dict(p,fail_at=raised),'pass'),
                             ('longer',dict(p,fail_at=value+((0,),)),'pass')]:
        request, expected = replay(q,raw(event),tapes[10],value,verdict,seed)
        yield name,request,expected


def boundary(raw_value):
    p = product(dict(kind='affine',lo=raw_value,hi=raw_value,scale=-1,offset=raw_value))
    run = ref.record(p,0,budget=1)
    event, = run['trace']
    if raw(event) != [raw_value] or event['draws'] != [(0,)]:
        raise ValueError('wrong cancellation')
    yield 'cancel',dict(program=p,seed=0,budget=1),run
    for name, upper, verdict in [('inclusive',0,'fail'),('excluded',-1,'pass')]:
        q = dict(p,fail_at=(-1,),fail_through=(upper,))
        yield name,*replay(q,[raw_value],public_values(event['choice_nodes']),(0,),verdict,0)


def campaign(seed):
    if seed == 0:
        rows = [dict(raw_value=x) for x in (-2**63-1,-2**63,0,2**63-1,2**63,2**64-1,2**64)]
        make = boundary
    else:
        rows = examples(seed)
        make = history
    cases = [[(n,ref.encode(q),ref.encode(r)) for n,q,r in make(**row)] for row in rows]
    return rows,cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1508101, __doc__)
