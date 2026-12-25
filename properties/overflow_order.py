"""Compare adjacent rounding and remapping regions on one replay tape."""
import hashlib
import json

from affine_history import run_campaign
from float_collision import EDGE, LIMIT
from float_product import check, verify
from float_verdict import word
import oracle
import reference as ref

STEPS = 'below tie flip above closed open stale'.split()
UNIT = 2.**104


def probes(distance, offset, depth, tail):
    # Below the midpoint the first choice rounds to M. The second
    # remaps to M-2U, M-U or M according to the lower endpoint.
    first, second = EDGE-distance, EDGE+offset
    target = (LIMIT,LIMIT-UNIT,tail)
    for name,floor,units,low,high,fails in [
        ('below',None,2,target,(LIMIT,LIMIT,True),False),
        ('tie',0.,1,target,target,True),
        ('flip',0.,1,target[:-1]+(not tail,),target[:-1]+(not tail,),False),
        ('above',LIMIT/2,0,target,(LIMIT,LIMIT,True),True),
        ('closed',LIMIT,0,(LIMIT,LIMIT,tail),(LIMIT,LIMIT,tail),True),
    ]:
        fields = [(first,32,word(LIMIT),floor),(second,32,word(LIMIT-units*UNIT),floor)]
        control = check(name,fields,tail,low,high,fails,depth)
        yield control
    _,req,expected = control
    # The exclusive predecessor and inclusive maximum denote the same
    # floor. Turning that floor into a ceiling invalidates both raw choices.
    for name,domain in [('open',dict(lo=LIMIT-UNIT,lo_open=True)),('stale',dict(hi=LIMIT))]:
        field = dict(kind='float',width=32,**domain)
        p = dict(kind='tuple',parts=[field,field,dict(kind='boolean')])
        gen = ref.g.tuples(oracle.generator(field),oracle.generator(field),ref.g.booleans())
        bound = (LIMIT,LIMIT,tail)
        for _ in range(depth):
            gen = ref.g.tuples(gen)
            p = dict(kind='tuple',parts=[p])
            bound = (bound,)
        changed = dict(req,program=dict(p,fail_at=bound,fail_through=bound))
        if name=='open':
            verify(name,req['blob'],gen,bound,bound,True,expected['trace'][0])
            opened = changed,expected
            yield name,changed,expected
        else:
            verify(name,req['blob'],gen,bound,bound,False,dict(draws=[]))
            yield name,changed,dict(control=opened,retry=True)


def campaign(seed):
    rows = []
    def draw(tc):
        rows.append(dict(distance=tc.draw(ref.g.integers(1,2**23)),
                         offset=tc.draw(ref.g.integers(0,2**23)),
                         depth=tc.draw(ref.g.integers(0,2)),tail=tc.draw(ref.g.booleans())))
    ref.h.run(draw,seed=seed,test_cases=12,phases=[ref.h.Phase.generate],database=None)
    if len(rows)!=12:
        raise ValueError('incomplete overflow order campaign')
    cases = [list(probes(**row)) for row in rows]
    return rows,cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


if __name__=='__main__':
    run_campaign(campaign,1607101,__doc__)
