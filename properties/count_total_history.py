"""Find a previously unseen packet total after ten valid cases and preserve the first failure."""
import hashlib
import json

from affine_history import oracle_check, ref, run_campaign
from oracle import record
from total_schedule import validate


def examples(seed):
    rows = []

    def draw(tc):
        hi = tc.draw(ref.g.sampled_from([10, 11, 12, 16, 32, 64, 65]))
        inner = tc.draw(ref.g.integers(0, 2**32-1))
        budget = tc.draw(ref.g.sampled_from([24, 25, 32, 48]))
        sized = tc.draw(ref.g.booleans())
        divisor = tc.draw(ref.g.sampled_from([1, 2, 3]))
        p = dict(kind='counted-sum', lo=0, hi=hi, sized=sized, multiple_of=divisor,
                 fail_at=hi*hi+1, shrink=False)
        tc.assume(all((hi, sized) != (r['program']['hi'], r['program']['sized']) for r in rows))
        scan = record(p, inner, budget=budget)
        tc.assume(scan['result']['status'] == 'pass')
        passed = [e['draws'] for e in scan['trace'] if e['verdict'] == 'pass']
        totals = [sum(xs[1:]) for xs in passed]
        index = next((i for i in range(10, len(passed)) if totals[i] not in totals[:i]
                      and passed[i][0] >= 6 and totals[i] != passed[i][0]), None)
        tc.assume(index is not None)
        rows.append(dict(program=p, seed=inner, budget=budget, index=index))

    ref.h.run(draw, seed=seed, test_cases=8, database=None, phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much])
    if len(rows) != 8:
        raise ValueError('missing late failures')
    return rows


def probes(program, seed, budget, index):
    scan = record(program, seed, budget=budget)
    validate(program, budget, scan)
    positions = [i for i, e in enumerate(scan['trace']) if e['verdict'] == 'pass']
    passed = [scan['trace'][i] for i in positions]
    event = passed[index]
    xs = event['draws']
    target = sum(xs[1:])
    if index < 10 or target in [sum(e['draws'][1:]) for e in passed[:index]]:
        raise ValueError('repeated or premature total')
    p = dict(program, fail_at=target, fail_through=target)
    for step, q, n in [('scan', program, budget), ('stop', p, index), ('fail', p, budget)]:
        run = scan if step == 'scan' else record(q, seed, budget=n)
        validate(q, n, run)
        if step == 'stop' and run['trace'] != scan['trace'][:positions[index-1]+1]:
            raise ValueError('wrong valid budget')
        if step == 'fail':
            if run['trace'][:-6] != scan['trace'][:positions[index]] or run['result']['draws'] != xs:
                raise ValueError('changed prefix or failure')
            blob = run['result']['blob']
        yield step, dict(program=q, seed=seed, budget=n), run
    for step, q, verdict in [('replay', p, 'fail'), ('repair', program, 'pass')]:
        oracle_check(q, seed, blob, xs if verdict == 'fail' else None)
        final = dict(event, phase='final', verdict=verdict)
        yield step, dict(op='replay', program=q, blob=blob), dict(trace=[final], result=dict(blob=blob))


def campaign(seed):
    rows = examples(seed)
    cases = [list(probes(**row)) for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1482401, __doc__)
