"""Replay nested tuple prefixes with opposing outer tie breakers."""
import hashlib
import json

from affine_history import ref, run_campaign
from flag_runs import examples
from forced_product import integer, product, replay


def probes(size, x, width, p, scale, offset, flag, nested):
    # Keep two ordinary draws between forced runs. An outer comparison
    # would give the opposite answer if the inner length were ignored.
    flags = tuple(bool(i % 2) for i in range(size))
    forced = [dict(kind='weighted', p=float(b)) for b in flags]
    ordinary = dict(kind='weighted', p=p)
    k = scale + (1 << (255 if nested else 64))
    y = offset if flag else -offset
    mapped = dict(integer(x-width,x+width),kind='affine',scale=k,offset=y-k*x)
    pair = product(ordinary,mapped)
    head = product(product(*forced),pair) if nested else product(*forced,ordinary,mapped)
    program = product(head,product(*forced))
    left = (flags,(flag,y)) if nested else (*flags,flag,y)
    value = (left,flags)
    nodes = [dict(type='boolean', constraints=dict(p=float(b)), was_forced=True, value=b)
             for b in flags]
    choices = nodes + [
        dict(type='boolean', constraints=dict(p=p), was_forced=False, value=flag),
        dict(type='integer', constraints=dict(min_value=x-width,max_value=x+width,
                                              shrink_towards=0,weights=None),
             was_forced=False,value=x)
    ] + nodes
    raw = [*range(size),flag,x]
    full = [*raw,*reversed(flags)]
    lower = (left[:-1], (True,))
    upper = (left+(0,), ())
    for name,tape,lo,hi,verdict in [
            ('overwrite',full,value,value,'fail'),
            ('extend',raw,value,value,'fail'),
            ('discard',full+[x,not flag],value,value,'fail'),
            ('inside',full,lower,upper,'fail'),
            ('below',raw,upper,upper,'pass'),
            ('above',full,lower,lower,'pass')]:
        q = dict(program,fail_at=lo,fail_through=hi)
        yield name,*replay(q,tape,choices,value,verdict,offset)


def singleton():
    q = product(dict(kind='weighted',p=0.0))
    nodes = [dict(type='boolean',constraints=dict(p=0.0),was_forced=True,value=False)]
    for name,tape in [('opposite',[True]),('integer',[1]),('empty',[]),('aligned',[False])]:
        yield name,*replay(dict(q,fail_at=(False,)),tape,nodes,(False,),'fail',0)
    yield 'repair',*replay(dict(q,fail_at=(True,)),[True],nodes,(False,),'pass',0)


def campaign(seed):
    if seed:
        rows = examples(seed)
        cases = [list(probes(**row)) for row in rows]
    else:
        rows,cases = [dict(seed=0)], [list(singleton())]
    return rows,cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign,1509101,__doc__)
