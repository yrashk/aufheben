"""Move a ceiling through a cancellation threshold and vary the raw mantissa."""
import hashlib
import json
import struct

from affine_history import run_campaign
from float_transfer import SIGN, stale, valid
import reference as ref

# Binary64 spacing at binary32 max. Use integers throughout the model.
UNIT = 1 << 75


def examples(seed):
    rows = []
    def draw(tc):
        rows.append(dict(exponent=tc.draw(ref.g.integers(128,1023)),
                         even=2*tc.draw(ref.g.integers(0,15)),
                         offset=tc.draw(ref.g.integers(1,32)),
                         reverse=tc.draw(ref.g.booleans()),
                         tail=tc.draw(ref.g.booleans())))
    ref.h.run(draw,seed=seed,test_cases=12,database=None,phases=[ref.h.Phase.generate])
    if len(rows)!=12:
        raise ValueError('incomplete cancellation histories')
    return rows


def word(value):
    return struct.unpack('>Q',struct.pack('>d',value))[0]


def field(exponent, index, side, offset):
    # Neighboring binary32 endpoints on either side of (index + 1/2) U.
    midpoint = (2*index+1)*(UNIT//2)
    spacing = 1 << (midpoint.bit_length()-24)
    delta = spacing//2 if index==0 and side<0 else spacing
    bound = midpoint + side*delta
    rounded = index + int(side>0 or (side==0 and index%2==1))
    # Each missing mantissa step costs two U for these small offsets.
    # Clamp only if cancellation would exceed the actual ceiling.
    projected = -max(bound,(rounded+2*offset)*UNIT)
    raw = SIGN | (((exponent+1024)<<52)-1-offset)
    return raw,32,word(projected),None,-float(bound)


def probes(exponent, even, offset, reverse, tail):
    def pair(name, side, k):
        fields = [field(exponent,i,side,k) for i in (even,even+1)]
        return valid(name,fields[::-1] if reverse else fields,tail)

    yield valid('half',[field(exponent,0,0,0)])
    yield valid('product',[field(exponent,0,0,1)])
    for side,name in [(-1,'below'),(0,'tie'),(1,'above')]:
        yield pair(name,side,0)
        yield pair('shift_'+name,side,offset)
    # Adding a finite lower bound excludes the overflow before narrowing.
    control = pair('shift_tie',0,offset)
    yield stale('finite',control,int(reverse),lo=-float.fromhex('0x1.fffffep127'))


def campaign(seed):
    rows = examples(seed)
    cases = [list(probes(**row)) for row in rows]
    return rows,cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign,1583101,__doc__)
