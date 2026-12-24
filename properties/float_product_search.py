"""Choose an observed product as the failure window and change just its Boolean field."""
import hashlib
import json

from affine_history import run_campaign
from float_product import verify
import oracle
import reference as ref


def probes(width, span, radius, order, depth, seed, budget):
    parts = [dict(kind='float',width=width,lo=-span,hi=span),
             dict(kind='integer',lo=-radius,hi=radius),dict(kind='boolean')]
    p = dict(kind='tuple',parts=[parts[i] for i in order])
    gens = [oracle.generator(parts[0]),ref.g.integers(-radius,radius),ref.g.booleans()]
    gen = ref.g.tuples(*(gens[i] for i in order))
    for _ in range(depth):
        p = dict(kind='tuple',parts=[p])
        gen = ref.g.tuples(gen)
    options = dict(generator=gen,budget=budget,phases=[ref.h.Phase.generate])
    sample = ref.record(p,seed,**options)['trace']
    if len(sample) != budget:
        raise ValueError('missing search prefix')
    target = sample[-1]['draws'][0]
    first = next(i for i,e in enumerate(sample) if e['draws'][0]==target)
    found = ref.record(dict(p,fail_at=target,fail_through=target),seed,**options)
    attempts = [e for e in found['trace'] if e['phase']=='generate']
    if attempts != sample[:first]+[dict(sample[first],verdict='fail')]:
        raise ValueError('window changed earlier draws')
    event = found['trace'][-1]
    if event != dict(attempts[-1],phase='final'):
        raise ValueError('unconfirmed product')
    blob = found['result']['blob']
    oracle.normalize_floats(event)
    event['draws'] = oracle.portable(event['draws'])
    values = target
    for _ in range(depth):
        values = values[0]
    i = order.index(0)
    oracle.validate_float(parts[0],dict(phase='generate',verdict='pass',
                          draws=[oracle.portable(values[i])],choice_nodes=[event['choice_nodes'][i]]))
    changed = tuple(not x if type(x) is bool else x for x in values)
    for _ in range(depth):
        changed = (changed,)
    for name, bound, fails in [('recorded',target,True),('flipped',changed,False)]:
        verify(name,blob,gen,bound,bound,fails,event)
        req = dict(op='replay',program=dict(p,fail_at=bound,fail_through=bound),blob=blob)
        final = dict(event,verdict='fail' if fails else 'pass')
        yield name, req, ref.encode(dict(trace=[final],result=dict(blob=blob)))


def campaign(seed):
    rows = []
    def draw(tc):
        rows.append(dict(width=tc.draw(ref.g.sampled_from([32,64])),
                         span=2.**tc.draw(ref.g.integers(-8,12)),
                         radius=tc.draw(ref.g.integers(1,90)),
                         order=tc.draw(ref.g.permutations([0,1,2])),
                         depth=tc.draw(ref.g.integers(0,2)),
                         seed=tc.draw(ref.g.integers(0,2**63-1)),
                         budget=tc.draw(ref.g.sampled_from([1,2,3,8,11,32]))))
    ref.h.run(draw,seed=seed,test_cases=64,phases=[ref.h.Phase.generate],database=None)
    cases = [list(probes(**row)) for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign,1589601,__doc__)
