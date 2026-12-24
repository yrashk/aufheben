"""Recompute the integer sampler when the third draw depends on the first two."""
import hashlib
import json

from affine_history import ref, run_campaign
from dependent_history import canonical, oracle_check, probes, validate, validate_dependent


def switches(trace, bits):
    def region(event):
        a, b, _ = event['draws']
        if a == b:
            return None
        return max((x if x >= 0 else ~x).bit_length() for x in (a,b)) > bits

    return {region(e) for e in trace[:10]} >= {True, False}


def examples(seed):
    rows = []

    def draw(tc):
        i = len(rows)
        bits = (63,127)[i//4]
        sign = (-1,1)[i%2]
        width = tc.draw(ref.g.sampled_from([31,127,255] if i%4 < 2 else [256,257,4097]))
        outside = tc.draw(ref.g.integers(1, width//2))
        end = 2**bits - int(sign > 0) + outside
        lo, hi = sorted((sign*end, sign*(end-width)))
        program = dict(kind='dependent', lo=lo, hi=hi)
        inner = tc.draw(ref.g.integers(0, 2**32-1)) ^ seed
        budget = tc.draw(ref.g.integers(11,21))
        divisor = tc.draw(ref.g.sampled_from([2,3,5]))
        trace = ref.record(program, inner, budget=11)['trace']
        tc.assume(switches(trace, bits))
        a,b,x = trace[9]['draws']
        u,v,y = trace[10]['draws']
        tc.assume(a != b and u == v == y and y in (a,b) and x != y)
        tc.assume(any((e['draws'][0] % divisor == 0) != (e['draws'][2] % divisor == 0)
                      for e in trace[:10]))
        rows.append(dict(program=program, seed=inner, budget=budget, divisor=divisor))

    ref.h.run(draw, seed=seed, test_cases=8, database=None, phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much])
    if len(rows) != 8:
        raise ValueError('missing dependent transition')
    return rows


def boundary(end, seed):
    # Minimal nonconstant domain. The first draw has the opposite parity
    # to the derived value in both the rejected and accepted case.
    p = dict(kind='dependent', lo=end-1, hi=end)
    filtered = dict(p, multiple_of=2, suppress_filter=True)
    run = ref.record(filtered, seed, budget=1)
    validate(filtered, run, 1)
    rejected = [end,end-1,end-1]
    accepted = [end-1,end,end]
    if [e['draws'] for e in run['trace']] != [rejected,accepted]:
        raise ValueError('lost opposite parities')
    yield 'filtered', dict(program=filtered, seed=seed, budget=1), run
    blob = canonical(tuple(accepted))
    for name, delta in [('original',0),('repair',1)]:
        q = dict(p, fail_at=end+delta)
        oracle_check(q, seed, blob, None if delta else accepted)
        event = dict(run['trace'][1], phase='final', verdict='pass' if delta else 'fail')
        validate_dependent(q, event)
        yield name, dict(op='replay',program=q,blob=blob), dict(trace=[event],result=dict(blob=blob))


def campaign(seed, *, wire=True):
    rows = examples(seed) if seed else [dict(end=x,seed=s) for x,s in [(0,7),(2**63,7),(2**127,64)]]
    histories = []
    for i, row in enumerate(rows):
        steps = list(probes(**row) if seed else boundary(**row))
        if seed and not switches(steps[0][2]['trace'], (63,127)[i//4]):
            raise ValueError('missing dynamic bounds')
        if wire:
            steps = [(name, ref.encode(q), ref.encode(r)) for name,q,r in steps]
        histories.append(steps)
    digest = hashlib.sha256(json.dumps(histories, sort_keys=True).encode()).hexdigest()
    return rows, histories, digest


if __name__ == '__main__':
    run_campaign(campaign,1513101,__doc__)
