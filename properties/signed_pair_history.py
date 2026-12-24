"""Redistribute a signed pair across zero, then widen a filtered sum window."""
import hashlib
import json

from affine_history import difference, ref, run_campaign
from pair_filter_history import program, probes as filtered_probes


def examples(seed):
    rows = [dict(lo=-9, hi=9, seed=0, budget=7, divisor=2),
            dict(lo=-9, hi=9, seed=0, budget=8, divisor=2)]

    def draw(tc):
        limits = [5, 7, 9, 16, 127, 128, 255, 256]
        lo = -tc.draw(ref.g.sampled_from(limits))
        hi = tc.draw(ref.g.sampled_from(limits))
        inner = tc.draw(ref.g.integers(0, 2**32-1))
        budget = tc.draw(ref.g.integers(4, 10))
        d = tc.draw(ref.g.integers(2, 5))
        row = dict(lo=lo, hi=hi, seed=inner, budget=budget, divisor=d)
        tc.assume(row not in rows)
        trace = ref.record(program(hi,lo), inner, budget=budget)['trace']
        totals = [sum(e['draws'][0]) for e in trace]
        t = totals[-1]
        tc.assume(t not in totals[:-1] and t % d == 0)
        tc.assume(3 <= sum(x % d == 0 for x in totals) < len(totals))
        x, y = trace[-1]['draws'][0]
        tc.assume(x > 0 and y < hi or x < 0 and y > lo)
        rows.append(row)

    ref.h.run(draw, seed=seed, test_cases=8, database=None, phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much])
    if len(rows) != 10:
        raise ValueError('missing signed pair histories')
    return rows


def probes(**row):
    for name, req, run in filtered_probes(**row):
        yield name, req, run
        if name != 'filtered':
            continue
        p = req['program']
        t, d = p['fail_at'], p['multiple_of']
        wide = dict(p, fail_at=t-d+1, fail_through=t+d-1)
        other = ref.record(wide, req['seed'], budget=req['budget'])
        if difference(run['trace'], other['trace']) or run['result'] != other['result']:
            raise ValueError('widening changed the filtered search')
        if not any(e['verdict'] == 'reject' and abs(sum(e['draws'][0])-t) < d
                   for e in other['trace']):
            raise ValueError('missing rejection in widened window')
        yield 'wide', dict(req, program=wide), other


def campaign(seed):
    rows = examples(seed)
    cases = [list(probes(**row)) for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1490001, __doc__)
