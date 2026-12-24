"""Exchange scalar and singleton predicates across domain edits and exact integer thresholds."""
import contextlib
import hashlib
import io
import json
import math
import sys

from affine_history import run_campaign
from float_product import verify
from float_transfer import valid
from float_verdict import word
import oracle
import reference as ref


def wrapped(value, depth):
    for _ in range(depth):
        value = (value,)
    return value


def program(p, depth):
    for _ in range(depth):
        p = dict(kind='tuple',parts=[p])
    return p


def generator(p, depth):
    gen = oracle.generator(p)
    for _ in range(depth):
        gen = ref.g.tuples(gen)
    return gen


def comparison(label, n, suffix, tail, name, field, p, target, fails, *, lower_only=False):
    _, req, expected = valid(name,[field])
    if suffix:
        _, extra, _ = valid(name,[field],tail)
        req['blob'] = extra['blob']
    event = expected['trace'][0]
    for _ in range(n):
        event['draws'] = [event['draws']]
    limit = wrapped(target,n)
    verify(name,req['blob'],generator(p,n),limit,None if lower_only else limit,fails,event)
    event['verdict'] = 'fail' if fails else 'pass'
    spec = dict(program(p,n),fail_at=limit,fail_through=limit)
    if lower_only:
        del spec["fail_through"]
    return label+'-'+name,ref.encode(dict(req,program=spec)),expected


def probes(exponent, negative, depth, suffix, tail, width):
    sign = -1 if negative else 1
    edge = sign*2.**exponent
    first = edge + sign*2.**(exponent-23)
    raw = math.nextafter(first,edge)
    side = 'hi' if negative else 'lo'
    lo, hi = sorted((edge,2*edge))
    bounds = dict(kind='float',width=32,lo=lo,hi=hi)
    opened = dict(bounds,**{side+'_open':True})
    widened = dict(opened,width=64)
    effective = sorted((math.nextafter(edge,first),2*edge))
    maximum = float.fromhex('0x1.fffffep127') if width==32 else sys.float_info.max

    for label, n in [('scalar',0),('wrapped',depth)]:
        def step(*args):
            return comparison(label,n,suffix,tail,*args)

        control = step('closed',(word(raw),32,word(first),lo,hi),bounds,first,True)
        yield control
        invalid = dict(bounds,**{side:math.nextafter(edge,0.)})
        for name, spec, error in [('open',opened,ref.h.DidNotReproduce),
                                  ('invalid',invalid,ref.h.errors.InvalidArgument)]:
            calls = []
            def prop(tc):
                calls.append(tc.draw(generator(spec,n)))
                raise AssertionError('unexpected callback')
            with contextlib.redirect_stderr(io.StringIO()):
                try:
                    ref.h.run(prop,reproduce_blob=control[1]['blob'],database=None)
                except error:
                    if calls:
                        raise ValueError('completed an invalid draw')
                else:
                    raise ValueError('expected rejection')
            limit = wrapped(first,n)
            change = dict(program(spec,n),fail_at=limit,fail_through=limit)
            yield label+'-'+name,dict(control[1],program=change),dict(control=control[1:],retry=True,invalid_argument=name=='invalid')

        field = (word(raw),64,word(raw),*effective)
        yield step('widen',field,widened,first,False)
        yield step('retarget',field,widened,raw,True)
        # The largest finite binary64 choice narrows to the binary32
        # maximum. Both exact integer neighbours round to that same float.
        extreme = (word(sys.float_info.max),width,word(maximum),None)
        for name, delta in [('equal',0),('neighbour',sign)]:
            yield step(name,extreme,dict(kind='float',width=width),int(maximum)+delta,delta==0)


def campaign(seed):
    rows = []
    def draw(tc):
        rows.append(dict(exponent=tc.draw(ref.g.integers(-40,50)),
                         negative=tc.draw(ref.g.booleans()),
                         depth=tc.draw(ref.g.integers(1,3)),
                         suffix=tc.draw(ref.g.booleans()),tail=tc.draw(ref.g.booleans()),
                         width=tc.draw(ref.g.sampled_from([32,64]))))
    ref.h.run(draw,seed=seed,test_cases=12,phases=[ref.h.Phase.generate],database=None)
    cases = [list(probes(**row)) for row in rows]
    return rows,cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign,1590101,__doc__)
