"""Vary health suppression, invalid budgets and replay on the same pair stream."""
import hashlib
import json

from affine_history import ref, run_campaign
from mixed_campaign import payload
from oracle import validate_sequence
from pair_filter_history import program, replays
from pair_replay import body


def examples(seed):
    rows = [dict(seed=0, hi=127, target=149, budget=9, size=3, divisor=3)]

    def draw(tc):
        hi = tc.draw(ref.g.sampled_from([63, 100, 127, 128, 255, 256]))
        target = tc.draw(ref.g.integers(hi+1, 2*hi-2))
        inner = tc.draw(ref.g.integers(0, 2**32-1))
        budget = tc.draw(ref.g.integers(2, 10))
        tc.assume(all(r['seed'] != inner and r['target'] != target for r in rows))
        p = dict(program(hi), multiple_of=target, suppress_filter=True,
                 fail_at=target, fail_through=target)
        r = ref.record(p, inner, budget=budget)
        gen = [e for e in r['trace'] if e['phase'] == 'generate']
        tc.assume(r['result']['status'] == 'fail' and len(gen) > 51)
        tc.assume(gen[-1]['draws'][0][1] < hi)
        partial = ref.record(dict(p, multiple_of=2*hi+1), inner, budget=budget)
        tc.assume(sum(e["verdict"] == "pass" for e in partial["trace"]) < budget)
        size = tc.draw(ref.g.integers(2, 5))
        divisor = tc.draw(ref.g.integers(2, 5))
        row = dict(seed=inner, hi=hi, target=target, budget=budget, size=size, divisor=divisor)
        blocked = ref.record(window(size, divisor), inner, budget=budget+4)
        tc.assume(blocked['result'] == dict(status='pass'))
        tc.assume(any(divisor < sum(e['draws'][0]) < 2*divisor for e in blocked['trace']))
        rows.append(row)

    ref.h.run(draw, seed=seed, test_cases=5, database=None, phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much])
    if len(rows) != 6:
        raise ValueError('missing health histories')
    return rows


def validate(p, budget, run):
    validate_sequence(p, run)
    valid = rejected = 0
    result = best = None
    improved = False
    for event in run['trace']:
        if event['verdict'] == 'interrupted':
            if best is None:
                raise ValueError('interruption before failure')
            continue
        xs, = event['draws']
        total = sum(xs)
        verdict = ('reject' if total % p['multiple_of'] else
                   'fail' if total == p['fail_at'] else 'pass')
        if event['verdict'] != verdict:
            raise ValueError('wrong pair verdict')
        if event['phase'] == 'generate':
            if result is not None:
                raise ValueError('continued past stopping point')
            if verdict == 'fail':
                result, best = 'fail', xs
            elif verdict == 'reject':
                rejected += 1
                if not p['suppress_filter'] and valid < 10 and rejected == 50:
                    result = 'health_check'
                elif rejected > 458 + 100*valid:
                    result = 'pass' if valid else 'unsatisfiable'
            else:
                valid += 1
                if valid == budget:
                    raise ValueError('did not reach exhaustion')
        elif best is None:
            raise ValueError('unexpected reduction')
        elif event.get('accepted'):
            if verdict != 'fail' or xs >= best:
                raise ValueError('invalid improvement')
            improved, best = True, xs
    if result == 'fail':
        minimum = [p['fail_at']-p['hi'], p['hi']]
        blob = run['result']['blob']
        if not improved or best != minimum or payload(blob) != body(minimum):
            raise ValueError('wrong pair minimum')
        expected = dict(status='fail', draws=[best], blob=blob)
    elif result == 'health_check':
        expected = dict(status=result, check='filter_too_much')
    else:
        expected = dict(status=result)
    if result is None or run['result'] != expected:
        raise ValueError('wrong stop')
    return result


def window(size, divisor):
    return dict(kind='list', minimum=1, maximum=size, lo=1, hi=divisor+1,
                multiple_of=divisor, fail_at=divisor+1, fail_through=2*divisor-1)


def probes(seed, hi, target, budget, size, divisor):
    base = dict(program(hi), multiple_of=target, fail_at=target, fail_through=target)
    strict = dict(base, suppress_filter=False)
    late = dict(base, suppress_filter=True)
    partial = dict(late, multiple_of=2*hi+1)
    empty = dict(partial, lo=1)
    runs = {}
    for name, p, status in [('strict', strict, 'health_check'), ('late', late, 'fail'),
                            ('partial', partial, 'pass'), ('empty', empty, 'unsatisfiable')]:
        run = runs[name] = ref.record(p, seed, budget=budget)
        if validate(p, budget, run) != status:
            raise ValueError(('missing path', name))
        yield name, dict(program=p, seed=seed, budget=budget), run
    prefix = runs['strict']['trace']
    if any(runs[name]['trace'][:len(prefix)] != prefix for name in ('late', 'partial')):
        raise ValueError('divergent prefix')
    yield from replays(strict, seed, runs['late'], 1)
    p = window(size, divisor)
    run = ref.record(p, seed, budget=budget+4)
    validate_sequence(p, run)
    valid = inside = 0
    for event in run['trace']:
        total = sum(event['draws'][0])
        verdict = 'reject' if total % divisor else 'pass'
        if event['phase'] != 'generate' or event['verdict'] != verdict:
            raise ValueError('failure window took precedence over rejection')
        valid += verdict == 'pass'
        inside += divisor < total < 2*divisor
    if not inside or valid != budget+4 or run['result'] != dict(status='pass'):
        raise ValueError('missing filtered window')
    yield 'blocked', dict(program=p, seed=seed, budget=budget+4), run


def campaign(seed):
    rows = examples(seed)
    cases = [list(probes(**row)) for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1488001, __doc__)
