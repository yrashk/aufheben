"""Cross both signed 128-bit seams within a dependent callback and replay it."""
import hashlib
import json

from affine_history import oracle_check, ref, run_campaign
from dependent_history import validate
from list_prefix import canonical


def crosses(xs, negative):
    a, b, x = [-v-1 for v in xs] if negative else xs
    return min(a, b) < 2**127 <= x <= max(a, b)


def intervals(count, below):
    lo = 2**127 - below
    hi = lo + count - 1
    yield 'positive', dict(kind='dependent', lo=lo, hi=hi)
    yield 'negative', dict(kind='dependent', lo=-hi-1, hi=-lo-1)


def examples(seed):
    rows = []

    def draw(tc):
        bits = tc.draw(ref.g.sampled_from([1, 7, 8, 16, 63, 64, 65, 126, 127, 129]))
        count = max(2, 2**bits + tc.draw(ref.g.integers(-1, 1)))
        below = tc.draw(ref.g.sampled_from([1, min(2**127, count//2), min(2**127, count-1)]))
        budget = tc.draw(ref.g.integers(10, 24))
        inner = tc.draw(ref.g.integers(0, 2**32-1))
        tc.assume(all((count, below) != (r['count'], r['below']) for r in rows))
        for side, p in intervals(count, below):
            trace = ref.record(p, inner, budget=budget)['trace']
            tc.assume(any(crosses(e['draws'], side == 'negative') for e in trace))
        rows.append(dict(count=count, below=below, seed=inner, budget=budget))

    ref.h.run(draw, seed=seed, test_cases=12, database=None, phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much])
    if len(rows) != 12:
        raise ValueError('missing seam crossings')
    return rows


def probes(count, below, seed, budget):
    for name, p in intervals(count, below):
        result = ref.record(p, seed, budget=budget)
        validate(p, result, budget)
        yield name, dict(program=p, seed=seed, budget=budget), result
        source = next(e for e in result['trace'] if crosses(e['draws'], name == 'negative'))
        xs = source['draws']
        saved = canonical(tuple(xs))
        for suffix, delta in [('replay', 0), ('repair', 1)]:
            q = dict(p, fail_at=xs[2]+delta)
            oracle_check(q, seed, saved, None if delta else xs)
            event = dict(source, phase='final', verdict='pass' if delta else 'fail')
            yield name+'_'+suffix, dict(op='replay', program=q, blob=saved), dict(trace=[event], result=dict(blob=saved))


def campaign(seed):
    rows = examples(seed)
    cases = [[(name, ref.encode(req), ref.encode(result)) for name, req, result in probes(**row)]
             for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1481001, __doc__)
