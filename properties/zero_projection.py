"""Exchange signed endpoints, then feed the projections back as raw choices."""
import hashlib
import json

from affine_history import run_campaign
from float_transfer import SIGN, valid, stale
import reference as ref


def examples(seed):
    rows = []
    def draw(tc):
        rows.append(dict(lower=tc.draw(ref.g.integers(128,1023)),
                         upper=tc.draw(ref.g.integers(128,1023)),
                         reverse=tc.draw(ref.g.booleans()),
                         tail=not tc.draw(ref.g.booleans())))
    ref.h.run(draw,seed=seed,test_cases=12,database=None,phases=[ref.h.Phase.generate])
    if len(rows)!=12:
        raise ValueError('incomplete endpoint histories')
    return rows


def probes(lower, upper, reverse, tail):
    # The first and last mantissa fractions land on opposite endpoints.
    positive = (lower+1023) << 52
    negative = SIGN | (((upper+1024) << 52)-1)

    def pair(name, first, second, raw=False):
        a,b = (first,second) if raw else (positive,negative)
        fields = [(a,32,first,-0.0 if first else 0.0),
                  (b,32,second,None,-0.0 if second else 0.0)]
        return valid(name,fields[::-1] if reverse else fields,tail)

    yield pair('both',SIGN,SIGN)
    yield pair('neither',0,0)
    yield pair('floor',SIGN,0)
    yield pair('ceiling',0,SIGN)
    yield pair('returned',SIGN,SIGN,True)
    direct = pair('crossed',SIGN,0,True)
    yield direct
    # Keep the other field and suffix intact. Both errors must recover.
    yield stale('tight_floor',direct,int(reverse),lo=0.0)
    yield stale('tight_ceiling',direct,int(not reverse),hi=-0.0)
    # The raw choices remain admissible when the width changes.
    fields = [(positive,64,positive,-0.0),(negative,64,negative,None,-0.0)]
    yield valid('widen',fields[::-1] if reverse else fields,tail)


def campaign(seed):
    rows = examples(seed)
    cases = [list(probes(**row)) for row in rows]
    digest = hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()
    return rows,cases,digest


if __name__ == '__main__':
    run_campaign(campaign,1582101,__doc__)
