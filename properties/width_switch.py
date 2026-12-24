"""Move a tuple's leading interval one step past a signed 128-bit endpoint."""
import hashlib
import json

from affine_history import ref, run_campaign
from diffuse_copy_public import public_values
from forced_product import integer, product, replay
from mapped_products import validate


def examples(seed):
    rows = []

    def generate(tc):
        i = len(rows)
        row = dict(sign=(-1,1)[i%2],width=(31,255,256,257,4097,65537)[i//2],
                   bits=tc.draw(ref.g.sampled_from([191,511,1024])),
                   nested=tc.draw(ref.g.booleans()),
                   scale=tc.draw(ref.g.sampled_from([-7,3,2**129+1])),
                   seed=seed ^ tc.draw(ref.g.integers(0,2**32-1)),
                   budget=tc.draw(ref.g.integers(6,9)))
        try:
            list(history(**row))
        except NoWitness:
            tc.assume(False)
            return
        rows.append(row)

    ref.h.run(generate,seed=seed,test_cases=12,database=None,phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much])
    if len(rows)!=12:
        raise ValueError('missing width')
    return rows


class NoWitness(Exception):
    pass


def history(sign,width,bits,nested,scale,seed,budget):
    edge = 2**127 - int(sign>0)
    paths = {}
    for name,end in [('touch',edge),('cross',edge+1),('far',2**bits+width)]:
        center = sign*(end-width)
        lo,hi = sorted((center,sign*end))
        head = dict(integer(lo,hi),kind='affine',scale=sign*scale,offset=-sign*scale*center)
        flag = dict(kind='weighted',p=float(sign>0))
        tail = integer(-10000,10000)
        p = product(product(head,flag),tail) if nested else product(head,flag,tail)
        run = ref.record(p,seed,budget=budget)
        nodes = validate(p,public_values(run['trace']))
        if len(nodes) != budget or any(e['verdict'] != 'pass' for e in run['trace']):
            raise ValueError('incomplete generation')
        states = []
        for a, b, c in nodes:
            if b['value'] is not (sign>0) or not b['was_forced']:
                raise ValueError('wrong forced position')
            d = sign*(a['value']-center)
            if not 0 <= d <= width or not -10000 <= c['value'] <= 10000:
                raise ValueError('out of bounds')
            states.append((d,c['value']))
        paths[name] = states
        yield name,ref.encode(dict(program=p,seed=seed,budget=budget)),ref.encode(run)
        if name=='cross':
            # The two samplers can consume equal numbers of words above
            # the narrow-pool cutoff. Require a tail shift only below it.
            chosen = next((i for i, (distance, tail_value) in enumerate(states)
                           if 1 < distance < width - 1
                           and distance != paths['touch'][i][0]
                           and (width >= 256 or tail_value != paths['touch'][i][1])), None)
            if chosen is None:
                raise NoWitness('missing sampler witness')
            value, = run['trace'][chosen]['draws']
            tape = [node['value'] for node in nodes[chosen]]
            repaired = (*value[:-1], value[-1] + 1)
            for suffix, limit, verdict in [('replay', value, 'fail'), ('repair', repaired, 'pass')]:
                yield suffix,*replay(dict(p,fail_at=limit),tape,nodes[chosen],value,verdict,seed)
    if paths['far'] != paths['cross']:
        raise ValueError('translation changed distance or next draw')


def campaign(seed):
    rows = examples(seed)
    cases = [list(history(**r)) for r in rows]
    return rows,cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign,1512101,__doc__)
