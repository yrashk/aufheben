"""Keep the same first failure and minimum while adding optional list elements."""
import hashlib
import json

from affine_history import oracle_check, ref, run_campaign
from oracle import validate_sequence, validate_sum_history


def runs(hi, threshold, ceiling, maximum, seed, budget):
    for name, cap in [('pair', 2), ('grow', maximum)]:
        p = dict(kind='list', minimum=2, maximum=cap, lo=0, hi=hi,
                 fail_at=threshold, fail_through=ceiling)
        yield name, dict(program=p, seed=seed, budget=budget), ref.record(p, seed, budget=budget)


def start(trace):
    return next((e['draws'] for e in trace if e['verdict'] == 'fail'), None)


def examples(seed):
    rows = [dict(hi=7, threshold=9, ceiling=12, maximum=3, seed=1, budget=16)]

    def draw(tc):
        hi = tc.draw(ref.g.sampled_from([3, 5, 7, 8, 9, 16, 17]))
        threshold = tc.draw(ref.g.integers(hi+1, 2*hi-1))
        row = dict(hi=hi, threshold=threshold, ceiling=tc.draw(ref.g.integers(threshold, 2*hi)),
                   maximum=tc.draw(ref.g.integers(3, 5)), seed=tc.draw(ref.g.integers(0, 2**32-1)),
                   budget=tc.draw(ref.g.integers(3, 20)))
        tc.assume(row not in rows)
        initial = None
        for _, _, run in runs(**row):
            trace = run['trace']
            tc.assume(any(e.get('accepted') for e in trace))
            tc.assume(any(e['verdict'] == 'interrupted' for e in trace))
            tc.assume(initial is None or start(trace) == initial)
            initial = start(trace)
        rows.append(row)

    ref.h.run(draw, seed=seed, test_cases=7, database=None, phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much])
    if len(rows) != 8:
        raise ValueError('missing transfer histories')
    return rows


def validate(p, run):
    validate_sequence(p, run)
    validate_sum_history(p, run)
    trace = run['trace']
    # One element cannot reach the threshold. Saturate the second before the first.
    target = [[p['fail_at']-p['hi'], p['hi']]]
    if run['result']['draws'] != target or not any(e.get('accepted') for e in trace):
        raise ValueError('wrong transfer minimum or missing improvement')
    prefixes = [e['choice_nodes'] for e in trace if e['verdict'] == 'interrupted']
    if not prefixes or len(prefixes) == len({json.dumps(x, sort_keys=True) for x in prefixes}):
        raise ValueError('missing repeated interruptions')
    if p['maximum'] > 2 and not any(e['phase'] == 'shrink' and e['draws'] and
                                    len(e['draws'][0]) > 2 for e in trace):
        raise ValueError('missing continuation probe')


def probes(**row):
    blobs = set()
    initial = None
    for name, req, run in runs(**row):
        p = req['program']
        validate(p, run)
        first = start(run['trace'])
        if initial is not None and first != initial:
            raise ValueError('different first failure')
        initial = first
        yield name, req, run
        blob = run['result']['blob']
        if blob in blobs:
            raise ValueError('different marker tapes coincided')
        blobs.add(blob)
        for suffix, delta in [('replay', 0), ('repair', 1)]:
            q = dict(p, fail_at=p['fail_at']+delta, fail_through=p['fail_through']+delta)
            oracle_check(q, req['seed'], blob, None if delta else run['result']['draws'])
            event = dict(run['trace'][-1], verdict='pass' if delta else 'fail')
            yield name+'_'+suffix, dict(op='replay', program=q, blob=blob), dict(trace=[event], result=dict(blob=blob))


def campaign(seed):
    rows = examples(seed)
    cases = [list(probes(**row)) for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1485001, __doc__)
