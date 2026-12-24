"""Replay signed finite overflow with no upper predicate after scalar or tuple projection."""
import hashlib
import json

from affine_history import run_campaign
from float_shape import comparison
from float_verdict import word
import reference as ref


def probes(exponent, full, negative, depth, suffix, tail):
    # Exact integer arithmetic. The two endpoint fractions are 0 and 1.
    magnitude = ((1 << 53) - 1 if full else 1 << 52) << (exponent - 52)
    endpoint = ((1 << 128) - (1 << 104)) * (1 if full else -1)
    for sign in (negative, not negative):
        raw = -magnitude if sign else magnitude
        for width, value in ((64,raw),(32,endpoint)):
            field = (word(float(raw)),width,word(float(value)),None)
            label = ('negative' if sign else 'positive') + str(width)
            for name, delta in [('below',-1),('equal',0),('above',1)]:
                yield comparison(label,depth,suffix,tail,name,field,
                                 dict(kind='float',width=width),value+delta,
                                 delta <= 0,lower_only=True)


def campaign(seed):
    rows = []
    def draw(tc):
        rows.append(dict(exponent=tc.draw(ref.g.one_of(ref.g.integers(128,1023),ref.g.just(1023))),
                         full=tc.draw(ref.g.booleans()), negative=tc.draw(ref.g.booleans()),
                         depth=tc.draw(ref.g.integers(0,3)),
                         suffix=tc.draw(ref.g.booleans()), tail=tc.draw(ref.g.booleans())))
    ref.h.run(draw,seed=seed,test_cases=12,phases=[ref.h.Phase.generate],database=None)
    cases = [list(probes(**row)) for row in rows]
    return rows,cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign,1591101,__doc__)
