"""Check required list prefixes across generation, filtering and replay."""
import hashlib
import json

from affine_history import oracle_check, ref, run_campaign
from conformance import difference
from variable_markers import canonical, expected, records, tape
from wide_replay import envelope


def examples(seed):
    rows = []

    def draw(tc):
        low = tc.draw(ref.g.integers(1, 7))
        high = low + tc.draw(ref.g.integers(1, 5))
        bound = tc.draw(ref.g.sampled_from([3, 127, 129, 32769]))
        inner = tc.draw(ref.g.integers(0, 2**32-1))
        budget = tc.draw(ref.g.integers(11, 24))
        divisor = tc.draw(ref.g.sampled_from([2, 3]))
        tc.assume(all((low, bound) != (r["program"]["minimum"], r["program"]["hi"]) for r in rows))
        p = dict(kind='list', minimum=low, maximum=high, lo=-bound, hi=bound)
        trace = ref.record(p, inner, budget=budget)['trace']
        tc.assume(any(len(e['draws'][0]) == high for e in trace))
        rows.append(dict(program=p, seed=inner, budget=budget, divisor=divisor))

    ref.h.run(draw, seed=seed, test_cases=12, database=None, phases=[ref.h.Phase.generate])
    if len(rows) != 12:
        raise ValueError('missing list shapes')
    return rows


def validate(p, trace, budget, *, expected_valid=None):
    valid = 0
    lo, hi = p['minimum'], p['maximum']
    for e in trace:
        xs, = e['draws']
        if not lo <= len(xs) <= hi or any(not p['lo'] <= x <= p['hi'] for x in xs):
            raise ValueError('list bounds')
        reject = sum(xs) % p.get('multiple_of', 1) != 0
        if e['phase'] != 'generate' or e['verdict'] != ('reject' if reject else 'pass'):
            raise ValueError('list verdict')
        if valid >= budget:
            raise ValueError('continued after budget')
        valid += not reject
        nodes = []
        for i in range(len(xs)+1):
            if lo != hi:
                prob = 1 - 1/(2 + min(max(lo, 5), (hi-lo)/2))
                nodes.append(dict(type='boolean', value=i < len(xs), was_forced=i < lo or i == hi,
                                  constraints=dict(p=prob)))
            if i < len(xs):
                bounds = dict(min_value=p['lo'], max_value=p['hi'], shrink_towards=0, weights=None)
                nodes.append(dict(type='integer', value=xs[i], was_forced=False, constraints=bounds))
        if difference(nodes, e['choice_nodes']):
            raise ValueError('wrong list markers or values')
    if valid != (budget if expected_valid is None else expected_valid):
        raise ValueError('incomplete generation')


def probes(program, seed, budget, divisor):
    low, high = program['minimum'], program['maximum']
    traces = {}
    for name, p in [('fixed', dict(program, maximum=low)), ('variable', program),
                    ('filtered', dict(program, multiple_of=divisor, suppress_filter=True))]:
        result = ref.record(p, seed, budget=budget)
        trace = traces[name] = result['trace']
        validate(p, trace, budget)
        yield name, dict(program=p, seed=seed, budget=budget), result
    # After ten valid tests, copying spans can change the next case.
    for a, b, c in zip(*(trace[:10] for trace in traces.values()), strict=True):
        if a['draws'][0] != b['draws'][0][:low] or b['draws'] != c['draws']:
            raise ValueError('forced markers changed the random stream')
    if len(traces['filtered']) <= budget:
        raise ValueError('no rejections')
    xs = next(e['draws'][0] for e in traces['variable'] if len(e['draws'][0]) == high)
    prefix = xs[:low]
    # A forced stop replaces a true marker and leaves the suffix unread.
    cut = dict(program, minimum=low-1, maximum=low)
    saved = canonical(tuple(xs))
    shortened = canonical(tuple(prefix))
    for name, p, blob, values, passing in [
        ('full', program, saved, xs, False),
        ('cut', cut, saved, prefix, False),
        ('reopen', program, shortened, prefix, False),
        ('repair', program, shortened, prefix, True),
        ('omit', cut, envelope(tape(records(prefix)[:-1]), False), prefix, False),
    ]:
        q = dict(p, fail_at=sum(values)+int(passing))
        oracle_check(q, seed, blob, None if passing else [values])
        yield name, dict(op='replay', program=q, blob=blob), expected(q, values, passing)


def campaign(seed):
    rows = examples(seed)
    cases = [list(probes(**row)) for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1477001, __doc__)
