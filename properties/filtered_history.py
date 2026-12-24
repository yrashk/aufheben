"""Keep the same passing and failing choices under two changes of units."""
import hashlib
import json

from affine_history import difference, oracle_check, ref, run_campaign


def programs(seed):
    rows = []

    def draw(tc):
        inner = tc.draw(ref.g.integers(0, 2**32-1))
        limit = tc.draw(ref.g.integers(10, 120))
        direction = tc.draw(ref.g.sampled_from([-1, 1]))
        bound = tc.draw(ref.g.integers(2, limit//2))
        parity = tc.draw(ref.g.integers(0, 1))
        scale = tc.draw(ref.g.sampled_from([1, 3, 5, 7]))
        budget = tc.draw(ref.g.integers(5, 24))
        a, b = sorted((direction * bound, direction * limit))
        p = dict(kind='affine', lo=-limit, hi=limit, scale=1, offset=parity,
                 multiple_of=2, fail_at=a+parity, fail_through=b+parity)
        trace = ref.record(p, inner, budget=budget)['trace']
        gen = [e for e in trace if e['phase'] == 'generate']
        shrink = [e for e in trace if e['phase'] == 'shrink']
        valid = sum(e['verdict'] != 'reject' for e in gen)
        tc.assume(valid >= 3 and gen[-1]['verdict'] == 'fail' and valid < len(gen))
        tc.assume(any(e['accepted'] for e in shrink) and any(e['verdict'] == 'reject' for e in shrink))
        rows.append(dict(program=p, seed=inner, budget=valid, scale=scale))

    ref.h.run(draw, seed=seed, test_cases=12, database=None, phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much])
    if len(rows) != 12:
        raise ValueError('incomplete generation')
    return rows


def validate(p, budget, trace):
    def fails(y):
        return p['fail_at'] <= y <= p['fail_through']

    for e in trace:
        y, = e['draws']
        verdict = 'reject' if y % 2 else 'fail' if fails(y) else 'pass'
        if verdict != e['verdict']:
            raise ValueError('wrong predicate order')
        if e['phase'] != 'unreported':
            node, = e['choice_nodes']
            if y != p['scale'] * node['value'] + p['offset']:
                raise ValueError('wrong units')
    gen = [e for e in trace if e['phase'] == 'generate']
    shrink = [e for e in trace if e['phase'] == 'shrink']
    if len(gen) <= budget or sum(e['verdict'] != 'reject' for e in gen) != budget:
        raise ValueError('wrong valid budget')
    if not any(e['accepted'] for e in shrink) or not any(e['verdict'] == 'reject' for e in shrink):
        raise ValueError('missing shrink paths')
    # Exhaust the small domain independently of the search algorithm.
    legal = [x for x in range(p['lo'], p['hi'] + 1)
             if not (p['scale']*x+p['offset']) % 2 and fails(p['scale']*x+p['offset'])]
    if trace[-1]['choice_nodes'][0]['value'] != min(legal, key=abs):
        raise ValueError('missed the closest allowed choice')


def probes(program, seed, budget, scale, shift=6):
    # An odd multiplier and an even shift preserve divisibility by two.
    base = ref.record(program, seed, budget=budget)
    original = base['trace']
    validate(program, budget, original)
    yield 'base', dict(program=program, seed=seed, budget=budget), base
    for name, factor in [('positive', scale), ('negative', -scale)]:
        def transform(x):
            return x * factor + shift
        a, b = sorted(map(transform, (program['fail_at'], program['fail_through'])))
        p = dict(program, scale=factor, offset=transform(program['offset']), fail_at=a, fail_through=b)
        short = ref.record(p, seed, budget=budget-1)
        full = ref.record(p, seed, budget=budget)
        validate(p, budget, full['trace'])
        expected = [dict(e, draws=[transform(e['draws'][0])]) for e in original]
        cut = [i+1 for i,e in enumerate(expected) if e['phase']=='generate' and e['verdict']=='pass'][-1]
        if short['result'] != dict(status='pass') or short['trace'] != expected[:cut]:
            raise ValueError('incorrect budget cutoff')
        if difference(expected, full['trace']) or full['result']['blob'] != base['result']['blob']:
            raise ValueError('unit change altered choices')
        x = full['trace'][-1]['choice_nodes'][0]['value']
        y = factor*x+p['offset']
        if y % 2 or not a <= y <= b or full['result']['draws'] != [y]:
            raise ValueError('invalid failure')
        yield name + '_short', dict(program=p, seed=seed, budget=budget-1), short
        yield name, dict(program=p, seed=seed, budget=budget), full
        blob = full['result']['blob']
        for suffix, q, verdict in [('replay', p, 'fail'), ('repair', dict(p, fail_at=b+1, fail_through=b+2), 'pass')]:
            oracle_check(q, seed, blob, [y] if verdict == 'fail' else None)
            event = dict(full['trace'][-1], verdict=verdict)
            yield name + '_' + suffix, dict(op='replay', program=q, blob=blob), dict(trace=[event], result=dict(blob=blob))


def inputs(cases):
    return [dict(family='filtered-' + name, **request) for history in cases
            for name, request, _ in history if 'op' not in request]


def campaign(seed):
    rows = programs(seed)
    cases = [list(probes(**row)) for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1473801, __doc__, export_inputs=inputs)
