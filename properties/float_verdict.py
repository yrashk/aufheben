"""Apply changed failure windows to the projected float, preserving the raw replay tape."""
import contextlib
import hashlib
import io
import json
import struct

from affine_history import run_campaign
from float_transfer import INF, QUIET, SIGN, valid
import oracle
import reference as ref


def word(x):
    return struct.unpack('>Q',struct.pack('>d',x))[0]


def check(name, field, floor, ceiling, fails):
    _, req, expected = valid(name,[field])
    return replay(name, req, expected, field[2], floor, ceiling, fails)


def replay(name, req, expected, projected, floor, ceiling, fails):
    p = dict(req['program'],fail_at=floor)
    if ceiling is None:
        p.pop('fail_through', None)
    else:
        p['fail_through'] = ceiling
    calls = []

    def prop(tc):
        x = tc.draw(oracle.generator(p))
        calls.append(word(x))
        if floor <= x and (ceiling is None or x <= ceiling):
            raise AssertionError(x)

    with contextlib.redirect_stderr(io.StringIO()):
        try:
            ref.h.run(prop, reproduce_blob=req['blob'], database=None)
        except ref.h.DidNotReproduce:
            if fails:
                raise
        except AssertionError:
            if not fails:
                raise
        else:
            raise ValueError('missing replay outcome')
    if calls != [projected]*(1 if fails else 4):
        raise ValueError((name, projected, calls))
    expected['trace'][0]['verdict'] = 'fail' if fails else 'pass'
    return name, dict(req,program=p), expected


def probes(exponent, power, payload, negative, width):
    # The first mantissa maps to the negative floor. The last loses
    # the positive ceiling in (-MAX32 + (MAX32 + ceiling)).
    edge = 2.**power
    raw = (exponent+1023) << 52
    last = SIGN | (raw + (1 << 52)-1)
    floor = (raw,32,word(-edge),-edge)
    yield check('floor',floor,-edge,-edge,True)
    yield check('exclude',floor,0.,edge,False)
    yield check('widen',(raw,64,raw,-edge),-edge,-edge,False)
    ceiling = (last,32,0,None,edge)
    yield check('cancel',ceiling,0.,0.,True)
    yield check('endpoint',ceiling,edge,edge,False)
    zero = SIGN if negative else 0
    tiny = 2.**(-149 if width == 32 else -1074)
    direct = (zero,width,zero,-0.,edge)
    yield check('zero',direct,0.,edge,True)
    yield check('strict',direct,tiny,edge,False)
    nan = zero | INF | QUIET | payload
    yield check('unordered',(nan,width,nan,None),-edge,edge,False)


def campaign(seed):
    rows = []
    def draw(tc):
        rows.append(dict(exponent=tc.draw(ref.g.integers(128,1023)),
                         power=tc.draw(ref.g.integers(-126,72)),
                         payload=tc.draw(ref.g.integers(1,QUIET-1)),
                         negative=tc.draw(ref.g.booleans()),
                         width=tc.draw(ref.g.sampled_from([32,64]))))
    ref.h.run(draw,seed=seed,test_cases=12,phases=[ref.h.Phase.generate],database=None)
    cases = [list(probes(**row)) for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign,1588101,__doc__)
