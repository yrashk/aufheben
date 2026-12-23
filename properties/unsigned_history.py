"""Cross the signed wire boundary during dependent draws and filtered reduction."""
import hashlib
import json

from affine_history import oracle_check, ref, run_campaign
from anchored_history import validate as validate_search
from dependent_history import validate as validate_interval
from list_prefix import canonical
from oracle import validate_dependent


def examples(seed):
    rows = []

    def draw(tc):
        width = tc.draw(ref.g.sampled_from([24, 127, 255, 256, 257, 511]))
        edge = 2**63
        below = tc.draw(ref.g.integers(1, width//2))
        hi = edge + width - below
        inner = tc.draw(ref.g.integers(0, 2**32-1))
        budget = tc.draw(ref.g.integers(11, 23))
        divisor = tc.draw(ref.g.sampled_from([2, 3, 5]))
        floor = edge + tc.draw(ref.g.integers(0, 7))
        tc.assume(all((hi, width) != (r['hi'], r['width']) for r in rows))
        scalar = dict(kind='integer', lo=hi-width, hi=hi, fail_at=floor,
                      fail_through=hi, multiple_of=divisor)
        trace = ref.record(scalar, inner, budget=budget)['trace']
        tc.assume(any(e.get('accepted') for e in trace))
        tc.assume(any(e['phase'] == 'shrink' and e['verdict'] == 'reject' for e in trace))
        interval = dict(kind='dependent', lo=hi-width, hi=hi)
        trace = ref.record(interval, inner, budget=budget)['trace']
        tc.assume(any(crossing(e['draws']) for e in trace))
        rows.append(dict(width=width, hi=hi, seed=inner, budget=budget, divisor=divisor, floor=floor))

    ref.h.run(draw, seed=seed, test_cases=10, database=None, phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much])
    if len(rows) != 10:
        raise ValueError('missing wire crossings')
    return rows


def crossing(xs):
    a, b, x = xs
    return min(a, b) < 2**63 <= x <= max(a, b)


def probes(width, hi, seed, budget, divisor, floor):
    for name, top in [('cross', hi), ('upper', 2**64-1)]:
        p = dict(kind='dependent', lo=top-width, hi=top)
        run = ref.record(p, seed, budget=budget)
        validate_interval(p, run, budget)
        yield name, dict(program=p, seed=seed, budget=budget), run
        if name == 'cross':
            event = next(e for e in run['trace'] if crossing(e['draws']))
        else:
            event = run['trace'][-1]
        xs = event['draws']
        q = dict(p, fail_at=xs[2])
        saved = canonical(tuple(xs))
        oracle_check(q, seed, saved, xs)
        final = dict(event, phase='final', verdict='fail')
        validate_dependent(q, final)
        yield name+'_replay', dict(op='replay', program=q, blob=saved), dict(trace=[final], result=dict(blob=saved))

    p = dict(kind='integer', lo=hi-width, hi=hi, fail_at=floor, fail_through=hi, multiple_of=divisor)
    run = ref.record(p, seed, budget=budget)
    minimum = validate_search(dict(p, scale=1, offset=0), run)
    saved = run['result']['blob']
    if minimum < 2**63 or saved != canonical((minimum,)):
        raise ValueError('wrong unsigned recording')
    yield 'search', dict(program=p, seed=seed, budget=budget), run
    for name, repaired in [('replay', False), ('repair', True)]:
        q = dict(p, fail_at=minimum+1) if repaired else p
        oracle_check(q, seed, saved, None if repaired else [minimum])
        event = dict(run['trace'][-1], verdict='pass' if repaired else 'fail')
        yield name, dict(op='replay', program=q, blob=saved), dict(trace=[event], result=dict(blob=saved))


def campaign(seed):
    rows = examples(seed)
    cases = [[(name, ref.encode(req), ref.encode(result)) for name, req, result in probes(**row)]
             for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1480001, __doc__)
