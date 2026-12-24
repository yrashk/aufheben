"""Change a flag from ordinary to forced and back across two real recordings."""
import hashlib
import json

from affine_history import ref, run_campaign
from flag_runs import examples
from forced_product import integer, product, replay
from mapped_products import validate
from diffuse_copy_public import public_values


def history(size, x, width, p, scale, offset, flag, nested):
    # The second ordinary flag and raw integer must not move when the
    # pivot changes. Include forced positions on either side of the pivot.
    flags = tuple(bool(i%2) for i in range(size))
    def bit(probability):
        return dict(kind='weighted',p=probability)
    lead = [bit(float(v)) for v in flags]
    field = dict(integer(x-width,x+width),kind='affine',scale=scale+2**129,offset=offset)

    def program(probability):
        inner = [bit(probability),field,bit(1-p)]
        if nested:
            return product(product(*lead),product(*inner),bit(float(flag)))
        return product(*lead,*inner,bit(float(flag)))

    def project(pivot,raw,tail):
        middle = (pivot,raw*field['scale']+offset,tail)
        return (flags,middle,flag) if nested else (*flags,*middle,flag)

    seed = offset + width
    budget = 3 + size
    original = program(p)
    run = ref.record(original,seed,budget=budget)
    if len(run['trace']) != budget:
        raise ValueError('incomplete generation')
    nodes = validate(original,public_values(run['trace']))[-1]
    if [n['was_forced'] for n in nodes] != [True]*size+[False]*3+[True]:
        raise ValueError('unexpected forced slot')
    tape = [n['value'] for n in nodes]
    old,raw,tail = tape[size:size+3]
    if tape[:size] != list(flags) or tape[-1] is not flag or not x-width <= raw <= x+width:
        raise ValueError('wrong neighbors')
    initial = project(old,raw,tail)
    if run['trace'][-1]['draws'] != [initial]:
        raise ValueError('wrong initial projection')
    yield 'generate', ref.encode(dict(program=original,seed=seed,budget=budget)),ref.encode(run)
    yield from transitions(original,program(float(not old)),tape,nodes,size,
                           lambda value: project(value,raw,tail),seed)


def transitions(original,forced,tape,nodes,size,project,seed):
    old = tape[size]
    p = nodes[size]['constraints']['p']
    initial,changed = project(old),project(not old)
    replacement = list(tape)
    replacement[size] = not old
    def step(name,q,source,value,threshold,verdict):
        choices = list(nodes)
        choices[size] = dict(nodes[size],constraints=dict(p=float(not old) if q is forced else p),
                             value=value,was_forced=q is forced)
        predicate = dict(q,fail_at=threshold,fail_through=threshold)
        yield name,*replay(predicate,source,choices,project(value),verdict,seed)

    yield from step('original',original,tape,old,initial,'fail')
    yield from step('force',forced,tape,not old,changed,'fail')
    if len(tape) > size+1:
        yield from step('short',forced,tape[:-1],not old,changed,'fail')
    yield from step('release',original,replacement,not old,changed,'fail')
    yield from step('stale',original,tape,old,changed,'pass')
    yield from step('repair',original,replacement,not old,initial,'pass')


def singleton():
    def program(p):
        return product(dict(kind='weighted',p=p))
    nodes = [dict(type='boolean',constraints=dict(p=0.5),value=False,was_forced=False)]
    yield from transitions(program(0.5),program(1.0),[False],nodes,0,lambda v:(v,),0)


def campaign(seed):
    if seed:
        rows = examples(seed)
        cases = [list(history(**row)) for row in rows]
    else:
        rows,cases = [dict(seed=0)],[list(singleton())]
    return rows,cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign,1510101,__doc__)
