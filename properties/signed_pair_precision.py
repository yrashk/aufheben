"""Cancel opposite signs above binary64 precision and replay against a rounded sum."""
import hashlib
import json

from affine_history import oracle_check, ref, run_campaign
from pair_filter_history import probes as filtered_probes, program


def examples(seed):
    rows = [dict(lo=-(2**59), hi=2**58+1, seed=20, budget=6, divisor=3)]

    def draw(tc):
        lo = -2**tc.draw(ref.g.integers(54,60))
        hi = 2**tc.draw(ref.g.integers(54,59)) + 1
        inner = tc.draw(ref.g.integers(0,2**32-1))
        limit = tc.draw(ref.g.integers(5,10))
        trace = ref.record(program(hi,lo), inner, budget=limit)['trace']
        totals = []
        candidates = []
        for budget, event in enumerate(trace, 1):
            x,y = event['draws'][0]
            t = x+y
            novel = t not in totals
            totals.append(t)
            if not novel or x*y >= 0 or int(float(t)) == t:
                continue
            for d in range(2,8):
                if t%d == 0 and 3 <= sum(v%d == 0 for v in totals) < budget:
                    candidates.append(dict(lo=lo, hi=hi, seed=inner, budget=budget, divisor=d))
        tc.assume(bool(candidates))
        row = tc.draw(ref.g.sampled_from(candidates))
        tc.assume(row not in rows)
        rows.append(row)

    ref.h.run(draw, seed=seed, test_cases=5, database=None, phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much, ref.h.HealthCheck.too_slow])
    if len(rows) != 6:
        raise ValueError('missing cancellation histories')
    return rows


def probes(row):
    for step, req, run in filtered_probes(**row):
        yield step, req, run
        if step != 'raw':
            continue
        x,y = next(e['draws'][0] for e in run['trace'] if e['verdict'] == 'fail')
        t = x+y
        rounded = int(float(t))
        if x*y >= 0 or t == rounded or run['result']['draws'] != [[0,t]]:
            raise ValueError('expected an inexact sum and complete transfer')
        p = dict(req['program'], fail_at=rounded, fail_through=rounded)
        blob = run['result']['blob']
        oracle_check(p, row['seed'], blob, None)
        event = dict(run['trace'][-1], verdict='pass')
        yield 'rounded', dict(op='replay', program=p, blob=blob), dict(trace=[event], result=dict(blob=blob))


def campaign(seed):
    rows = examples(seed)
    cases = [list(probes(row)) for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1493001, __doc__)
