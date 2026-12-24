"""Compare projected floats inside tuples, stopping at the first unequal field."""
import contextlib
import hashlib
import io
import json

from affine_history import run_campaign
from float_transfer import INF, SIGN, QUIET, valid
from float_verdict import word
import oracle
import reference as ref


def check(name, fields, tail, low, high, fails, depth=0):
    _, req, expected = valid(name, fields, tail)
    p = req['program']
    event = expected['trace'][0]
    gen = ref.g.tuples(*(oracle.generator(part) for part in p['parts'][:-1]), ref.g.booleans())
    for _ in range(depth):
        gen = ref.g.tuples(gen)
        p = dict(kind='tuple', parts=[p])
        low, high = (low,), (high,)
        event['draws'] = [event['draws']]
    verify(name,req['blob'],gen,low,high,fails,event)
    event['verdict'] = 'fail' if fails else 'pass'
    return name, dict(req,program=dict(p,fail_at=low,fail_through=high)), expected


def verify(name, blob, gen, low, high, fails, event):
    calls = []

    def prop(tc):
        value = tc.draw(gen)
        calls.append(oracle.portable(value))
        if low <= value and (high is None or value <= high):
            raise AssertionError(value)

    with contextlib.redirect_stderr(io.StringIO()):
        try:
            ref.h.run(prop, reproduce_blob=blob, database=None)
        except ref.h.DidNotReproduce:
            if fails:
                raise
        except AssertionError:
            if not fails:
                raise
        else:
            raise ValueError('missing replay outcome')
    if calls != event['draws']*(1 if fails else 4):
        raise ValueError((name, calls, event))


def probes(exponent, tail, negative, payload, depth, wide):
    edge = 2.**exponent
    mid = word(edge + 2.**(exponent-24))
    field = (mid,32,word(edge),None)
    same = (edge,tail)
    yield check('tie',[field],tail,same,same,True)
    yield check('suffix',[field],tail,(edge,not tail),(edge,not tail),False)
    yield check('widen',[(mid,64,mid,None)],tail,same,same,False)
    yield check('nested',[field],tail,same,same,True,depth)
    yield check('prefix',[field],tail,(edge,),(edge,),False,depth)
    yield check('zero',[(SIGN,32,SIGN,None)],tail,(0.,False),(0.,True),True)
    # The integer bound cannot be represented by binary64. A conversion
    # would let the suffix decide the comparison.
    n = 1 << wide
    big = word(float(n))
    yield check('integer',[(big,64,big,None)],tail,(n+1,False),(n+2,True),False)
    nan = INF | QUIET | payload | (SIGN if negative else 0)
    fields = [field,(nan,64,nan,None)]
    for name, a, b, fails in [('skip',0.,2*edge,True), ('lower',edge,2*edge,False),
                              ('upper',0.,edge,False)]:
        yield check(name,fields,tail,(a,-1.,False),(b,1.,True),fails)


def campaign(seed):
    rows = []
    def draw(tc):
        rows.append(dict(exponent=tc.draw(ref.g.integers(-20,24)),
                         tail=tc.draw(ref.g.booleans()),negative=tc.draw(ref.g.booleans()),
                         payload=tc.draw(ref.g.integers(1,QUIET-1)),
                         depth=tc.draw(ref.g.integers(1,3)),wide=tc.draw(ref.g.integers(53,61))))
    ref.h.run(draw,seed=seed,test_cases=12,phases=[ref.h.Phase.generate],database=None)
    cases = [list(probes(**row)) for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign,1589101,__doc__)
