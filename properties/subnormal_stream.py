"""Replay a generated subnormal collision through changed domains and widths."""
import hashlib
import json

from affine_history import run_campaign
from float_product import verify
from float_stream import sample
from float_transfer import stale
from float_verdict import word
from mixed_campaign import generator, reference
import reference as ref

STEPS = 'single longer fresh wide narrow reveal retarget tighten'.split()


def probes(power, negative, limit, budget, seed):
    tiny = (-1 if negative else 1)*2.**-149
    far = tiny*(1 << power)
    near = far-tiny
    lo,hi = sorted((near,far))
    single = sample('single',32,lo,hi,limit,0,1)
    longer = sample('longer',32,lo,hi,limit,0,budget)
    wide = sample('wide',64,lo,hi,limit,0,1)
    event = single[2]['trace'][0]
    first,second = longer[2]['trace'][:2]
    raw = event['choice_nodes'][0]['value']
    suffix = event['draws'][0][1:]
    if (first['draws'][0] != [['f64',f'{word(far):016x}'],0,False] or second!=event
            or not 0 < (raw-near)/tiny < .5
            or event['draws'][0][0]!=['f64',f'{word(near):016x}']
            or wide[2]['trace'][0]['draws'][0]!=[['f64',f'{word(raw):016x}'],*suffix]):
        raise ValueError(('missing rounding or suffix control',single,wide))
    yield single
    yield longer
    yield sample('fresh',32,lo,hi,limit,seed,budget)
    yield wide
    final,blob = reference(single[1])
    if final!=dict(event,phase='final',verdict='fail'):
        raise ValueError('failure changed generation')
    for name,src,target,fails in [('narrow',single,near,True),('reveal',wide,near,False),
                                  ('retarget',wide,raw,True)]:
        bound = (target,*suffix)
        p = src[1]['program']
        observed = dict(src[2]['trace'][0],phase='final',verdict='fail' if fails else 'pass')
        verify(name,blob,generator(p),bound,bound,fails,observed)
        req = dict(op='replay',program=dict(p,fail_at=bound,fail_through=bound),blob=blob)
        yield name,req,dict(trace=[observed],result=dict(blob=blob))
    control = ('original',dict(op='replay',program=single[1]['program'],blob=blob),
               dict(trace=[final],result=dict(blob=blob)))
    yield stale('tighten',control,0,**({'lo':near} if negative else {'hi':near}))


def campaign(seed):
    rows = []
    def draw(tc):
        rows.append(dict(power=tc.draw(ref.g.integers(1,23)),negative=tc.draw(ref.g.booleans()),
                         limit=tc.draw(ref.g.integers(9,200)),
                         budget=tc.draw(ref.g.sampled_from([3,9,10,11,32])),
                         seed=tc.draw(ref.g.integers(0,2**63-1))))
    ref.h.run(draw,seed=seed,test_cases=12,phases=[ref.h.Phase.generate],database=None)
    if len(rows)!=12:
        raise ValueError('incomplete subnormal histories')
    cases = [list(probes(**row)) for row in rows]
    return rows,cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


if __name__=='__main__':
    run_campaign(campaign,1608101,__doc__)
