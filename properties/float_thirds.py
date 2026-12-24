"""Replay adjacent overflowing fractions through cancellation at one and two thirds."""
import hashlib
import json

from affine_history import run_campaign
from float_collision import MASK, LIMIT
from float_shape import comparison
from float_transfer import SIGN
from float_verdict import word
import reference as ref


def probes(exponent, reverse, depth, suffix, tail):
    # With one finite endpoint at half the maximum the span is 3M/2.
    # Use integer multiples of 2**74 for the three rounded residuals.
    for negative in (reverse, not reverse):
        side = 'hi' if negative else 'lo'
        label = 'two' if negative else 'one'
        center = ((exponent+1023)<<52) + (2 if negative else 1)*(MASK//3)
        if negative:
            center |= SIGN
        sign = 1 if negative else -1

        def step(name, delta, bound, opened, expected, threshold):
            p = dict(kind='float', width=32, **{side:sign*bound})
            if opened:
                p[side+'_open'] = True
            effective = sign*(bound - 2.**103 if opened else bound)
            domain = (None,effective) if negative else (effective,None)
            field = (center+delta,32,word(expected),*domain)
            return comparison(label,depth,suffix,tail,name,field,p,threshold,
                              expected >= threshold,lower_only=True)

        half = LIMIT/2
        unit = 1 << 74
        yield step('left',-1,half,False,-6*unit,0)
        yield step('zero',0,half,False,0,0)
        yield step('alias',0,2.**127,True,0,0)
        yield step('miss',0,2.**127,True,0,1)
        right = (4 if negative else 5)*unit
        yield step('right',1,half,False,right,9*(unit//2))
        yield step('exact',1,half,False,right,right)
        yield step('next',1,half,False,right,right+1)
        # Moving one binary32 step changes the projected sign at fixed raw bits.
        shift = float.fromhex('0x1.555556p102')
        yield step('inward',0,half,True,-sign*shift,0)
        yield step('outward',0,2.**127,False,sign*shift,0)


def campaign(seed):
    rows = []
    def draw(tc):
        rows.append(dict(exponent=tc.draw(ref.g.integers(128,1023)),
                         reverse=tc.draw(ref.g.booleans()),depth=tc.draw(ref.g.integers(0,3)),
                         suffix=tc.draw(ref.g.booleans()),tail=tc.draw(ref.g.booleans())))
    ref.h.run(draw,seed=seed,test_cases=12,phases=[ref.h.Phase.generate],database=None)
    cases = [list(probes(**row)) for row in rows]
    return rows,cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign,1592101,__doc__)
