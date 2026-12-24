"""Keep the same pair search while charging the budget only for divisible sums."""
import hashlib
import json

from affine_history import difference, oracle_check, ref, run_campaign
from mixed_campaign import payload
from oracle import validate_sequence
from pair_replay import body


def program(hi, lo=0):
    return dict(kind='list', lo=lo, hi=hi, minimum=2, maximum=2)


def examples(seed):
    rows = [dict(hi=9, seed=0, budget=8, divisor=2)]

    def draw(tc):
        row = dict(hi=tc.draw(ref.g.sampled_from([5, 7, 9, 16, 127, 128, 255, 256, 32768])),
                   seed=tc.draw(ref.g.integers(0, 2**32-1)), budget=tc.draw(ref.g.integers(4, 10)),
                   divisor=tc.draw(ref.g.integers(2, 5)))
        tc.assume(row not in rows)
        trace = ref.record(program(row['hi']), row['seed'], budget=row['budget'])['trace']
        totals = [sum(e['draws'][0]) for e in trace]
        tc.assume(totals[-1] not in totals[:-1] and totals[-1] % row['divisor'] == 0)
        valid = sum(t % row['divisor'] == 0 for t in totals)
        tc.assume(3 <= valid < len(totals))
        x, y = trace[-1]['draws'][0]
        tc.assume(x > 0 and y < row['hi'])
        rows.append(row)

    ref.h.run(draw, seed=seed, test_cases=9, database=None, phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much])
    if len(rows) != 10:
        raise ValueError('missing pair histories')
    return rows


def order(pair):
    # Magnitude first, positive before negative at equal distance.
    return [(abs(x), x < 0) for x in pair]


def validate(raw, filtered, p, valid):
    validate_sequence(p, raw)
    validate_sequence(p, filtered)
    expected = []
    best = None
    rejects = set()
    for e in raw['trace']:
        if e['verdict'] == 'interrupted':
            expected.append(e)
            continue
        xs, = e['draws']
        total = sum(xs)
        verdict = 'fail' if total == p['fail_at'] else 'pass'
        if e['verdict'] != verdict:
            raise ValueError('wrong unfiltered verdict')
        if total % p['multiple_of']:
            verdict = 'reject'
        if verdict == 'reject':
            rejects.add(e['phase'])
        if e['phase'] == 'generate' and verdict == 'fail':
            best = xs
        if e.get('accepted'):
            if verdict != 'fail' or order(xs) >= order(best):
                raise ValueError('invalid redistribution')
            best = xs
        expected.append(dict(e, verdict=verdict))
    if rejects != {'generate', 'shrink'} or difference(expected, filtered['trace']):
        raise ValueError('changed choices or missing rejection')
    if sum(e['phase'] == 'generate' and e['verdict'] != 'reject' for e in expected) != valid:
        raise ValueError('wrong valid count')
    right = max(p['lo'], min(p['hi'], p['fail_at']))
    target = [p['fail_at']-right, right]
    result = filtered['result']
    if (best != target or result['draws'] != [target] or raw['result'] != result
            or payload(result['blob']) != body(target)):
        raise ValueError('wrong minimum or recording')


def probes(hi, seed, budget, divisor, lo=0):
    base = program(hi, lo)
    generated = ref.record(base, seed, budget=budget)['trace']
    totals = [sum(e['draws'][0]) for e in generated]
    valid = sum(x % divisor == 0 for x in totals)
    raw = dict(base, fail_at=totals[-1], fail_through=totals[-1])
    p = dict(raw, multiple_of=divisor)
    whole = ref.record(raw, seed, budget=budget)
    short = ref.record(p, seed, budget=valid-1)
    filtered = ref.record(p, seed, budget=valid)
    actual = [e['draws'] for e in whole['trace'] if e['phase'] == 'generate']
    if len(actual) != budget or actual != [e['draws'] for e in generated]:
        raise ValueError('changed generation before first failure')
    validate(whole, filtered, p, valid)
    cut = max(i+1 for i,v in enumerate(totals[:-1]) if v % divisor == 0)
    if short['result'] != dict(status='pass') or short['trace'] != filtered['trace'][:cut]:
        raise ValueError('wrong last passing callback')
    for label, q, size, run in [('raw', raw, budget, whole), ('short', p, valid-1, short),
                                ('filtered', p, valid, filtered)]:
        yield label, dict(program=q, seed=seed, budget=size), run
    yield from replays(p, seed, filtered, divisor)


def replays(p, seed, filtered, divisor):
    blob = filtered['result']['blob']
    for label, delta in [('replay', 0), ('repair', divisor)]:
        q = dict(p, fail_at=p['fail_at']+delta, fail_through=p['fail_at']+delta)
        oracle_check(q, seed, blob, None if delta else filtered['result']['draws'])
        event = dict(filtered['trace'][-1], verdict='pass' if delta else 'fail')
        yield label, dict(op='replay', program=q, blob=blob), dict(trace=[event], result=dict(blob=blob))


def campaign(seed):
    rows = examples(seed)
    cases = [list(probes(**row)) for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1487001, __doc__)
