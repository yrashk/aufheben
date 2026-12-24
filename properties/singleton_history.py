"""Wrap a filtered signed integer in a one-element list without changing its tape."""
import hashlib
import json

from affine_history import difference, oracle_check, ref, run_campaign
from mixed_campaign import payload
from oracle import validate_sequence
from pair_replay import body


def scalar(lo, hi, cut, divisor):
    left, right = (lo, cut) if cut < 0 else (cut, hi)
    return dict(kind='integer', lo=lo, hi=hi, multiple_of=divisor,
                fail_at=left, fail_through=right)


def endpoint(cut, divisor):
    distance = ((abs(cut)+divisor-1)//divisor)*divisor
    return -distance if cut < 0 else distance


def exercised(run, target):
    return (run['result'].get('draws') == [target] and
            any(e.get('accepted') for e in run['trace']) and
            {e['phase'] for e in run['trace'] if e['verdict'] == 'reject'} == {'generate','shrink'})


def examples(seed, *, explore=False):
    rows = [dict(lo=-100, hi=100, cut=-9, divisor=2, seed=0, budget=12),
            dict(lo=-100, hi=100, cut=9, divisor=2, seed=3, budget=12)]

    def draw(tc):
        d = tc.draw(ref.g.integers(2, 5))
        distance = tc.draw(ref.g.sampled_from([1, 7, 11, 125, 127, 128, 255, 256, 32767]))
        cut = distance if len(rows)%2 else -distance
        limit = 2*(distance+d)
        lo = -tc.draw(ref.g.integers(limit, 8*limit))
        hi = tc.draw(ref.g.integers(limit, 8*limit))
        inner = tc.draw(ref.g.integers(0, 2**32-1))
        budget = tc.draw(ref.g.integers(3, 16))
        tc.assume(all((r['cut'],r['divisor']) != (cut,d) for r in rows))
        run = ref.record(scalar(lo, hi, cut, d), inner, budget=budget)
        if not explore:
            tc.assume(exercised(run, endpoint(cut,d)))
        generation = [e for e in run['trace'] if e['phase'] == 'generate']
        tc.assume(any(e['verdict'] == 'reject' for e in generation))
        tc.assume(generation[-1]['verdict'] == 'fail')
        tc.assume(abs(generation[-1]['draws'][0]) > abs(endpoint(cut,d)))
        rows.append(dict(lo=lo, hi=hi, cut=cut, divisor=d, seed=inner, budget=budget))

    ref.h.run(draw, seed=seed, test_cases=8, database=None, phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much])
    if len(rows) != 10:
        raise ValueError('missing singleton histories')
    return rows


def validate(p, target, raw, wrapped, stalled=False):
    validate_sequence(p, wrapped)
    if not stalled and not exercised(raw, target):
        raise ValueError('missing reduction or rejection')
    best = None
    expected = []
    for event in raw['trace']:
        x, = event['draws']
        verdict = ('reject' if x % p['multiple_of'] else
                   'fail' if p['fail_at'] <= x <= p['fail_through'] else 'pass')
        if event['verdict'] != verdict:
            raise ValueError('wrong scalar verdict')
        if event['phase'] == 'generate' and verdict == 'fail':
            best = x
        if event.get('accepted'):
            if verdict != 'fail' or abs(x) >= abs(best):
                raise ValueError('invalid improvement')
            best = x
        expected.append(dict(event, draws=[[x]]))
    if difference(expected, wrapped['trace']):
        raise ValueError('wrapper changed trace')
    if stalled:
        if abs(best) <= abs(target) or raw['result']['draws'] != [best]:
            raise ValueError('missing smaller failure')
        target = best
    blob = raw['result']['blob']
    if (best != target or payload(blob) != body([target]) or
            wrapped['result'] != dict(status='fail', draws=[[target]], blob=blob)):
        raise ValueError('wrong minimum or recording')


def probes(lo, hi, cut, divisor, seed, budget, *, stalled=False):
    p = scalar(lo, hi, cut, divisor)
    q = dict(p, kind='list', minimum=1, maximum=1)
    target = endpoint(cut, divisor)
    raw = ref.record(p, seed, budget=budget)
    wrapped = ref.record(q, seed, budget=budget)
    validate(q, target, raw, wrapped, stalled)
    for name, program, run in [('scalar', p, raw), ('single', q, wrapped)]:
        yield name, dict(program=program, seed=seed, budget=budget), run
    found, = raw['result']['draws']
    fixed = dict(q, fail_through=found-1) if cut < 0 else dict(q, fail_at=found+1)
    for name, program, source, dest in [('unbox', p, wrapped, raw), ('box', q, raw, wrapped),
                                        ('repair', fixed, raw, wrapped)]:
        blob = source['result']['blob']
        failed = name != 'repair'
        oracle_check(program, seed, blob, dest['result']['draws'] if failed else None)
        event = dict(dest['trace'][-1], verdict='fail' if failed else 'pass')
        yield name, dict(op='replay', program=program, blob=blob), dict(trace=[event], result=dict(blob=blob))

    if stalled:
        # Record the closest admissible integer on a singleton domain,
        # then reopen it under the original, wider list constraints.
        narrowed = ref.record(dict(p, lo=target, hi=target), seed, budget=1)
        blob = narrowed['result']['blob']
        if payload(blob) != body([target]):
            raise ValueError('wrong endpoint recording')
        oracle_check(q, seed, blob, [[target]])
        event = dict(wrapped['trace'][-1], draws=[[target]])
        node, = event['choice_nodes']
        event['choice_nodes'] = [dict(node, value=target)]
        yield 'nearer', dict(op='replay', program=q, blob=blob), dict(trace=[event], result=dict(blob=blob))


def campaign(seed):
    rows = examples(seed)
    cases = [list(probes(**row)) for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1489001, __doc__)
