"""Shrink a filtered distance from either end of a one-sided interval."""
import hashlib
import json

from affine_history import oracle_check, ref, run_campaign


def program(origin, width, divisor, threshold, sign):
    lo, hi = sorted((sign*origin, sign*(origin+width)))
    return dict(kind='affine', lo=lo, hi=hi, scale=sign, offset=-origin,
                multiple_of=divisor, fail_at=threshold, fail_through=width)


def placements(row):
    for side, sign in [('lower', 1), ('upper', -1)]:
        for suffix, shift in [('', 0), ('_53', 2**53), ('_60', 2**60)]:
            yield side+suffix, program(**dict(row, origin=row['origin']+shift), sign=sign)


def examples(seed, layout=placements):
    rows = []

    def draw(tc):
        row = dict(origin=tc.draw(ref.g.integers(1, 1000)),
                   width=tc.draw(ref.g.integers(24, 200)),
                   divisor=tc.draw(ref.g.sampled_from([2, 3, 5])),
                   threshold=tc.draw(ref.g.integers(2, 15)))
        inner = tc.draw(ref.g.integers(0, 2**32-1))
        budget = tc.draw(ref.g.integers(4, 21))
        for _, p in layout(row):
            trace = ref.record(p, inner, budget=budget)['trace']
            tc.assume(any(e.get('accepted') for e in trace))
            tc.assume(any(e['phase'] == 'shrink' and e['verdict'] == 'reject' for e in trace))
        rows.append(dict(**row, seed=inner, budget=budget))

    ref.h.run(draw, seed=seed, test_cases=16, database=None, phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much])
    if len(rows) != 16:
        raise ValueError('incomplete generated histories')
    return rows


def validate(p, run):
    best = None
    seen = set()
    confirmations = 0
    for e in run['trace']:
        y, = e['draws']
        verdict = ('reject' if y % p['multiple_of'] else
                   'fail' if y >= p['fail_at'] else 'pass')
        if verdict != e['verdict'] or not 0 <= y <= p['fail_through']:
            raise ValueError('invalid distance or verdict')
        if e['phase'] == 'unreported':
            confirmations += 1
            if y != best or e['choice_nodes'] is not None:
                raise ValueError('wrong confirmation')
            continue
        node, = e['choice_nodes']
        bounds = dict(min_value=p['lo'], max_value=p['hi'], shrink_towards=0, weights=None)
        if node != ref.encode(dict(type='integer', value=p['scale'] * (y-p['offset']),
                        constraints=bounds, was_forced=False)):
            raise ValueError('wrong anchor')
        if e['phase'] == 'generate' and best is not None:
            raise ValueError('continued generating after failure')
        if e['phase'] == 'generate' and verdict == 'fail':
            best = y
            seen.add(y)
        if e['phase'] == 'shrink':
            if y in seen or e['accepted'] != (verdict == 'fail' and y < best):
                raise ValueError('cache or adoption')
            seen.add(y)
            if e['accepted']:
                best = y
    minimum = next(y for y in range(p['fail_at'], p['fail_through']+1) if y % p['multiple_of'] == 0)
    if not any(e.get('accepted') for e in run['trace']) or not any(
            e['phase'] == 'shrink' and e['verdict'] == 'reject' for e in run['trace']):
        raise ValueError('missing reduction or rejected candidate')
    if confirmations != 5 or run['trace'][-1]['phase'] != 'final':
        raise ValueError('missing confirmation or final replay')
    if best != minimum or run['result']['draws'] != [minimum] or run['trace'][-1]['draws'] != [minimum]:
        raise ValueError(('minimum', p, minimum, best))
    return minimum


def probes(seed, budget, layout=placements, **shape):
    translated = {}
    for name, p in layout(shape):
        full = ref.record(p, seed, budget=budget)
        minimum = validate(p, full)
        if name.endswith(('_53', '_60', '_128', '_190')):
            normalized = [{k: v for k, v in e.items() if k != 'choice_nodes'} for e in full['trace']]
            if translated.setdefault(p['scale'], normalized) != normalized:
                raise ValueError('translation changed the distance history')
        yield name, dict(program=p, seed=seed, budget=budget), full
        blob = full['result']['blob']
        for suffix, q, verdict in [('replay', p, 'fail'),
                                    ('repair', dict(p, fail_at=minimum+1), 'pass')]:
            oracle_check(q, seed, blob, [minimum] if verdict == 'fail' else None)
            event = dict(full['trace'][-1], verdict=verdict)
            yield name+'_'+suffix, dict(op='replay', program=q, blob=blob), dict(trace=[event], result=dict(blob=blob))


def campaign(seed):
    rows = examples(seed)
    cases = [list(probes(**row)) for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1476001, __doc__)
