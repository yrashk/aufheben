"""Remove the failure predicate, then vary which projected choices spend the budget."""
import hashlib
import json

from affine_history import ref, run_campaign
from projected_health import probes, programs


def released(program, seed, budget):
    original = {name: (q['program'], result) for name, q, result in probes(program, seed, budget)}
    for name, (p, expected) in original.items():
        if name in ('open', 'replay', 'repair'):
            continue
        q = {k:v for k,v in p.items() if k not in ('fail_at','fail_through')}
        run = ref.record(q, seed, budget=budget)
        if any(run[k] != expected[k] for k in ('trace','result')):
            raise ValueError('removing an unreachable predicate changed generation')
        yield name, dict(program=q, seed=seed, budget=budget), run

    # The suppressed stream supplies 459 raw choices. Predict the
    # exact prefix consumed by each filter without using its observed verdicts.
    source = original['odd_empty'][1]['trace']
    d = program['multiple_of']
    first = source[0]['choice_nodes'][0]['value']
    p = {k:v for k,v in program.items() if k not in ('fail_at','fail_through')}
    for name, q in [
        ('generate', p),
        ('parity', dict(p, scale=p['scale']+d, offset=(1-first%2)*d)),
        ('divisor', dict(p, scale=2*d, multiple_of=3*d, offset=2*d*(1-first%3))),
    ]:
        predicted = []
        valid = 0
        period = {'generate':1, 'parity':2, 'divisor':3}[name]
        for e in source:
            x = e['choice_nodes'][0]['value']
            y = q['scale']*x+q['offset']
            good = (x-first+1) % period == 0
            valid += good
            predicted.append(dict(e, draws=[y], verdict='pass' if good else 'reject'))
            if valid == budget:
                break
        if valid != budget or (name != 'generate' and len(predicted) <= budget):
            raise ValueError('missing filter path')
        run = ref.record(q, seed, budget=budget)
        if run['trace'] != predicted or run['result'] != dict(status='pass'):
            raise ValueError('wrong projected prefix')
        yield name, dict(program=q, seed=seed, budget=budget), run


def campaign(seed):
    rows = programs(seed)
    cases = [[(n, ref.encode(q), ref.encode(r)) for n,q,r in released(**row)] for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1504301, __doc__)
