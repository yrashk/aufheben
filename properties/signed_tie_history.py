"""Prefer positive raw choices on a filtered tie, then exclude that half."""
import hashlib
import json

from affine_history import difference, oracle_check, ref, run_campaign


def program(lo, hi, distance, scale):
    # Both signs of each odd multiple survive the filter, including ±distance.
    a, b = sorted((scale*(lo+distance), scale*(hi+distance)))
    return dict(kind='affine', lo=lo, hi=hi, scale=scale, offset=scale*distance,
                multiple_of=abs(scale)*2*distance, fail_at=a, fail_through=b)


def examples(seed):
    rows = []

    def draw(tc):
        d = tc.draw(ref.g.integers(1, 5))
        lo = -tc.draw(ref.g.integers(5*d, 250))
        hi = tc.draw(ref.g.integers(-lo, 350))
        inner = tc.draw(ref.g.integers(0, 2**32-1))
        budget = tc.draw(ref.g.integers(1, 15))
        scale = tc.draw(ref.g.sampled_from([2, 3, 7, 11]))
        p = program(lo, hi, d, scale)
        run = ref.record(p, inner, budget=budget)
        first = next((e for e in run['trace'] if e['verdict'] == 'fail'), None)
        tc.assume(first is not None and first['draws'][0] < 0)
        row = dict(lo=lo, hi=hi, distance=d, scale=scale, seed=inner, budget=budget)
        tc.assume(row not in rows)
        rows.append(row)

    ref.h.run(draw, seed=seed, test_cases=12, database=None, phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much])
    if len(rows) != 12:
        raise ValueError('missing negative starts')
    return rows


def validate(p, run):
    def mapped(x):
        return p['scale']*x+p['offset']

    def verdict(y):
        if y % p['multiple_of']:
            return 'reject'
        return 'fail' if p['fail_at'] <= y <= p['fail_through'] else 'pass'

    def rank(x):
        return abs(x), x < 0

    best = None
    seen = set()
    accepted = []
    for e in run['trace']:
        y, = e['draws']
        if e['verdict'] != verdict(y):
            raise ValueError('predicate order')
        if e['phase'] == 'unreported':
            if y != mapped(best):
                raise ValueError('confirmation changed')
            continue
        node, = e['choice_nodes']
        x = node['value']
        if mapped(x) != y or not p['lo'] <= x <= p['hi']:
            raise ValueError('mapping or bounds')
        if e['phase'] == 'generate' and verdict(y) == 'fail':
            best = first = x
            seen.add(x)
        if e['phase'] == 'shrink':
            better = verdict(y) == 'fail' and rank(x) < rank(best)
            if x in seen or e['accepted'] != better:
                raise ValueError('wrong tie order or duplicate attempt')
            seen.add(x)
            if better:
                best = x
                accepted.append(x)
    minimum = min((x for x in range(p['lo'], p['hi']+1) if verdict(mapped(x)) == 'fail'), key=rank)
    if best != minimum or run['result']['draws'] != [mapped(minimum)]:
        raise ValueError(('wrong minimum', p, best, minimum))
    if not (first < 0 and 0 in seen and -minimum in seen and accepted):
        raise ValueError('missing sign probes')
    if minimum > 0 and accepted[0] != -first:
        raise ValueError('missing sign flip')


def probes(lo, hi, distance, scale, seed, budget):
    original = None
    for label, factor in [('positive', scale), ('negative', -scale)]:
        p = program(lo, hi, distance, factor)
        run = ref.record(p, seed, budget=budget)
        validate(p, run)
        if original:
            mirrored = [dict(e, draws=[-e['draws'][0]]) for e in original['trace']]
            if difference(mirrored, run['trace']) or original['result']['blob'] != run['result']['blob']:
                raise ValueError('reflection changed raw choices')
        original = run
        yield label, dict(program=p, seed=seed, budget=budget), run
    changed = dict(p, fail_at=0)
    narrow = ref.record(changed, seed, budget=budget)
    validate(changed, narrow)
    yield 'exclude', dict(program=changed, seed=seed, budget=budget), narrow
    for name, source, q, verdict in [('replay', run, p, 'fail'), ('repair', run, changed, 'pass'),
                                     ('opposite', narrow, changed, 'fail')]:
        blob = source['result']['blob']
        oracle_check(q, seed, blob, source['result']['draws'] if verdict == 'fail' else None)
        event = dict(source['trace'][-1], verdict=verdict)
        yield name, dict(op='replay', program=q, blob=blob), dict(trace=[event], result=dict(blob=blob))


def campaign(seed):
    rows = examples(seed)
    cases = [list(probes(**row)) for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1484001, __doc__)
