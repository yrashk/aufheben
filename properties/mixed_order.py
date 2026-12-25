"""Replay integer prefixes against floating bounds before an unordered suffix."""
import hashlib
import json
import struct
import zlib

from affine_history import run_campaign
from float_product import verify
from float_transfer import INF, QUIET, SIGN, float_node
import oracle
import reference as ref
from wide_replay import envelope, tape

STEPS = 'integer lower upper tied tied-upper below above fraction negative-fraction'.split()


def probes(bits, negative, sign, payload, depth, compressed, width):
    # The unit neighbor is lost by conversion to binary64. The float bound
    # itself has an exact integral value, even if its decimal spelling differs.
    base = (-1 if negative else 1) << bits
    nan = INF | QUIET | payload | (SIGN if sign else 0)
    for name,x,low,high,fails in [
        ('integer',base+1,base,base+2,True),
        ('lower',base+1,float(base),base+2,True),
        ('upper',base-1,base-2,float(base),True),
        ('tied',base,float(base),base+2,False),
        ('tied-upper',base,base-2,float(base),False),
        ('below',base-1,float(base),base+2,False),
        ('above',base+1,base-2,float(base),False),
        ('fraction',0,-0.5,0.5,True),
        ('negative-fraction',-1,-1.5,-0.5,True),
    ]:
        lo,hi = (base-2,base+2) if abs(x)>1 else (-2,2)
        first = dict(kind='integer',lo=lo,hi=hi)
        last = dict(kind='float',width=width)
        p = dict(kind='tuple',parts=[first,last])
        gen = ref.g.tuples(ref.compile_generator(first),oracle.generator(last))
        values = [x,['f64',f'{nan:016x}']]
        lower,upper = (low,0.),(high,0.)
        for _ in range(depth):
            p = dict(kind='tuple',parts=[p])
            gen = ref.g.tuples(gen)
            lower,upper,values = (lower,),(upper,),[values]
        body = b'\2' + tape(x)[1:] + struct.pack('<BQ',2,nan)
        blob = envelope(body, compressed)
        canonical = envelope(body,len(zlib.compress(body))<len(body))
        constraints = dict(min_value=lo,max_value=hi,weights=None,shrink_towards=0)
        nodes = [dict(type='integer',value=x,was_forced=False,constraints=constraints),
                 float_node(nan,width)]
        event = dict(draws=[values],phase='final',choice_nodes=nodes,
                     verdict='fail' if fails else 'pass')
        # Equality reaches NaN on either side. Only strict interior prefixes
        # can fail. Compare against the exact rational value of each endpoint.
        a,b = low.as_integer_ratio()
        c,d = high.as_integer_ratio()
        if (a < b*x and d*x < c) != fails:
            raise ValueError('incorrect prefix verdict')
        verify(name,blob,gen,lower,upper,fails,event)
        request = dict(op='replay',program=dict(p,fail_at=lower,fail_through=upper),blob=blob)
        yield name,ref.encode(request),ref.encode(dict(trace=[event],result=dict(blob=canonical)))


def campaign(seed):
    rows = []
    def draw(tc):
        rows.append(dict(bits=tc.draw(ref.g.sampled_from([65,53,62,64,79,127])),
                         negative=tc.draw(ref.g.booleans()),sign=tc.draw(ref.g.booleans()),
                         payload=tc.draw(ref.g.integers(0,QUIET-1)),depth=tc.draw(ref.g.integers(0,2)),
                         compressed=tc.draw(ref.g.booleans()),width=tc.draw(ref.g.sampled_from([32,64]))))
    ref.h.run(draw,seed=seed,test_cases=12,phases=[ref.h.Phase.generate],database=None)
    if len(rows)!=12:
        raise ValueError('incomplete mixed order campaign')
    cases = [list(probes(**row)) for row in rows]
    return rows,cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


if __name__=='__main__':
    run_campaign(campaign,1605101,__doc__)
