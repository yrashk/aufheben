"""Widen a list failure window only across filtered sums and preserve the search."""
import hashlib
import json

from affine_history import difference, oracle_check, ref, run_campaign
from oracle import validate_sequence


def program(hi, maximum, divisor):
    total = (hi//divisor+1)*divisor
    return dict(kind='list', lo=0, hi=hi, minimum=2, maximum=maximum,
                multiple_of=divisor, fail_at=total, fail_through=total)


def examples(seed):
    rows = [dict(program=program(7, 4, 3), seed=0, budget=10)]

    def draw(tc):
        p = program(tc.draw(ref.g.sampled_from([4, 5, 7, 8, 9, 12])),
                    tc.draw(ref.g.integers(3, 5)), tc.draw(ref.g.integers(2, 4)))
        row = dict(program=p, seed=tc.draw(ref.g.integers(0, 2**32-1)), budget=tc.draw(ref.g.integers(4, 20)))
        tc.assume(row not in rows)
        trace = ref.record(p, row['seed'], budget=row['budget'])['trace']
        first = next((e for e in trace if e['verdict'] == 'fail'), None)
        tc.assume(first and len(first['draws'][0]) > 2)
        tc.assume(any(e['phase'] == 'generate' and e['verdict'] == 'reject' for e in trace))
        tc.assume(any(e['phase'] == 'shrink' and e['verdict'] == 'reject' and
                      abs(sum(e['draws'][0])-p['fail_at']) < p['multiple_of'] for e in trace))
        rows.append(row)

    ref.h.run(draw, seed=seed, test_cases=7, database=None, phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much])
    if len(rows) != 8:
        raise ValueError('missing filtered transfer histories')
    return rows


def validate(p, run):
    validate_sequence(p, run)
    best = None
    rejected = set()
    shortened = interrupted = False
    for event in run['trace']:
        if event['verdict'] == 'interrupted':
            interrupted = True
            continue
        xs, = event['draws']
        total = sum(xs)
        verdict = ('reject' if total % p['multiple_of'] else
                   'fail' if p['fail_at'] <= total <= p['fail_through'] else 'pass')
        if event['verdict'] != verdict:
            raise ValueError('filter must precede predicate')
        if verdict == 'reject' and (event['phase'] == 'generate' or p['fail_at'] <= total <= p['fail_through']):
            rejected.add(event['phase'])
        if event['phase'] == 'generate' and verdict == 'fail':
            best = xs
        if event.get('accepted'):
            if verdict != 'fail' or (len(xs), xs) >= (len(best), best):
                raise ValueError('invalid improvement')
            shortened |= len(xs) < len(best)
            best = xs
    if rejected != {'generate', 'shrink'} or not shortened or not interrupted:
        raise ValueError('missing filtered shrink paths')
    # The interval contains one multiple. Enumerate legal pairs in tape order.
    values = range(p['hi']+1)
    target = next([x,y] for x in values for y in values if (x+y)%p['multiple_of'] == 0
                  and p['fail_at'] <= x+y <= p['fail_through'])
    if run['result']['draws'] != [target] or run['trace'][-1]['draws'] != [target]:
        raise ValueError('wrong least pair')


def probes(program, seed, budget):
    gap = program['multiple_of']-1
    wide = dict(program, fail_at=program['fail_at']-gap, fail_through=program['fail_at']+gap)
    exact = ref.record(program, seed, budget=budget)
    expanded = ref.record(wide, seed, budget=budget)
    validate(wide, expanded)
    if difference(exact['trace'], expanded['trace']) or exact['result'] != expanded['result']:
        raise ValueError('filtered window changed the search')
    yield 'exact', dict(program=program, seed=seed, budget=budget), exact
    yield 'widen', dict(program=wide, seed=seed, budget=budget), expanded
    blob = exact['result']['blob']
    for label, p in [('replay', wide), ('repair', dict(wide, fail_at=program['fail_at']+1))]:
        passing = label == 'repair'
        oracle_check(p, seed, blob, None if passing else exact['result']['draws'])
        event = dict(exact['trace'][-1], verdict='pass' if passing else 'fail')
        yield label, dict(op='replay', program=p, blob=blob), dict(trace=[event], result=dict(blob=blob))


def campaign(seed):
    rows = examples(seed)
    cases = [list(probes(**row)) for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1486001, __doc__)
