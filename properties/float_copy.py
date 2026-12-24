"""Distinguish raw float span copies hidden by rounding, then replay under changed widths."""
import hashlib
import json

from affine_history import run_campaign
from float_product import check
from float_verdict import word
from mixed_campaign import generator
import oracle
import reference as ref


def sample(name, widths, lo, hi, depth, seed, budget):
    parts = [dict(kind='float',width=w,lo=lo,hi=hi) for w in widths]
    p = dict(kind='tuple',parts=parts+[dict(kind='boolean')])
    gen = generator(p)
    for _ in range(depth):
        p = dict(kind='tuple',parts=[p])
        gen = ref.g.tuples(gen)
    run = ref.record(p,seed,budget=budget,generator=gen,phases=(ref.h.Phase.generate,))
    if len(run['trace']) != budget or run['result'] != dict(status='pass'):
        raise ValueError('missing generation callback')
    for event in run['trace']:
        event['draws'] = oracle.portable(event['draws'])
        values = event['draws'][0]
        for _ in range(depth):
            values, = values
        nodes = event['choice_nodes']
        if len(nodes)!=3 or nodes[2]['value'] is not values[2] or any(n['was_forced'] for n in nodes):
            raise ValueError('missing suffix')
        for i,part in enumerate(parts):
            oracle.validate_float(part,dict(event,draws=[values[i]],choice_nodes=[nodes[i]]))
    return name,dict(program=p,seed=seed,budget=budget),ref.encode(run)


def probes(exponent, depth, reverse, seed, budget):
    lo = 2.**exponent
    hi = lo + 2.**(exponent-23)
    same = sample('copy',(32,32),lo,hi,depth,0,13)
    widths = (64,32) if reverse else (32,64)
    split = sample('split',widths,lo,hi,depth,0,13)
    a,b = [s[2]['trace'] for s in (same,split)]
    def raw(event):
        return tuple(n['value'] for n in event['choice_nodes'])
    x,y,tail = raw(a[9])
    if not (lo < x < y < (lo+hi)/2 and raw(b[9]) == (x,y,tail)
            and raw(a[10]) == (y,y,tail) and raw(a[11]) == (x,x,tail)
            and a[9]['draws'] == a[10]['draws'] == a[11]['draws']
            and all(raw(e)[0] != raw(e)[1] for e in b[10:12])):
        raise ValueError('missing hidden donor pair or width control')
    yield same
    yield split
    yield sample('fresh',(32,32),lo,hi,depth,seed,budget)
    for label,donor in [('second',y),('first',x)]:
        def replay(name, width, target, fails):
            projected = lo if width == 32 else donor
            field = (word(donor),width,word(projected),lo,hi)
            bound = (target,target,tail)
            return check(label+'-'+name,[field,field],tail,bound,bound,fails,depth)
        yield replay('hidden',32,lo,True)
        yield replay('visible',64,y,donor == y)
        yield replay('changed',64,x,donor == x)


def campaign(seed):
    rows = []
    def draw(tc):
        rows.append(dict(exponent=tc.draw(ref.g.integers(-100,100)),
                         depth=tc.draw(ref.g.integers(0,2)),reverse=tc.draw(ref.g.booleans()),
                         seed=tc.draw(ref.g.integers(0,2**63-1)),
                         budget=tc.draw(ref.g.sampled_from([1,9,10,11,12,13,24,32]))))
    ref.h.run(draw,seed=seed,test_cases=12,phases=[ref.h.Phase.generate],database=None)
    cases = [list(probes(**row)) for row in rows]
    return rows,cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign,1593101,__doc__)
