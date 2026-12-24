"""Keep nested list stops aligned with a following integer and project one inner recording."""
import hashlib
import json

from affine_history import oracle_check, ref, run_campaign
from mixed_campaign import payload
from oracle import record, validate_composed_draw
from pair_replay import body
from variable_markers import FALSE, TRUE, canonical, expected, records, tape
from wide_replay import envelope


def layout(low, high, rows, bound):
    inner = dict(kind='sequence', minimum=low, maximum=high,
                 element=dict(kind='integer', lo=-bound, hi=bound))
    outer = dict(kind='sequence', minimum=2, maximum=rows, element=inner)
    return dict(kind='tuple', parts=[outer, dict(kind='integer', lo=101, hi=119)])


def crossing(e, high):
    groups, tail = e['draws'][0]
    return (len(groups[0]) == high and any(len(xs) < high for xs in groups[1:])
            and 101 <= tail <= 119)


def examples(seed):
    rows = []

    def draw(tc):
        low = tc.draw(ref.g.integers(1, 3))
        shape = dict(low=low, high=low+tc.draw(ref.g.integers(1, 3)),
                     rows=tc.draw(ref.g.integers(2, 4)),
                     bound=tc.draw(ref.g.sampled_from([3, 128, 129, 32768])))
        inner = tc.draw(ref.g.integers(0, 2**32-1))
        budget = tc.draw(ref.g.integers(11, 21))
        tc.assume(all(shape != r['shape'] for r in rows))
        run = record(layout(**shape), inner, budget=budget)
        tc.assume(any(crossing(e, shape['high']) for e in run['trace'][1:10]))
        rows.append(dict(shape=shape, seed=inner, budget=budget))

    ref.h.run(draw, seed=seed, test_cases=10, database=None, phases=[ref.h.Phase.generate])
    if len(rows) != 10:
        raise ValueError('missing nested marker witnesses')
    return rows


def serialize(groups, tail, rows, replace):
    parts = []
    for i, xs in enumerate(groups):
        if rows > 2:
            parts.append(TRUE)
        child = records(xs)
        if replace and i == 0:
            child[0] = FALSE
            child[-1] = body([-1])[4:]
        parts.extend(child)
    if rows > 2:
        parts.append(FALSE)
    return tape(parts + [body([tail])[4:]])


def probes(shape, seed, budget):
    p = layout(**shape)
    low, high, rows = shape['low'], shape['high'], shape['rows']
    short = record(p, seed, budget=10)
    full = record(p, seed, budget=budget)
    if short['trace'] != full['trace'][:10]:
        raise ValueError('schedule changed fresh nested draws')
    yield 'prefix', dict(program=p, seed=seed, budget=10), short
    yield 'extended', dict(program=p, seed=seed, budget=budget), full
    source = next(e for e in short['trace'] if crossing(e, high))
    groups, tail = source['draws'][0]
    fields = [ref.g.weighted_booleans(float(n['value'])) if n['type'] == 'boolean'
              else ref.g.integers(n['value'], n['value']) for n in source['choice_nodes']]
    saved = ref.record(p, seed, generator=ref.g.tuples(*fields), fail_always=True, budget=1)['result']['blob']
    if payload(saved) != serialize(groups, tail, rows, False):
        raise ValueError('incorrect nested tape')
    for name, blob in [('nested', saved), ('replace', envelope(serialize(groups, tail, rows, True), False))]:
        actual = ref.record(p, seed, blob, fail_always=True)
        final = dict(source, phase='final', verdict='fail')
        validate_composed_draw(p, final)
        # Explicit replay exposes callback values without observed nodes.
        if actual['trace'] != [dict(final, phase='unreported', choice_nodes=None)]:
            raise ValueError('forced slot displaced a sibling')
        yield name, dict(op='replay', program=p, blob=blob), dict(trace=[final], result=dict(blob=saved))
    xs = groups[0]
    flat = dict(kind='list', minimum=low, maximum=high, **{k:p['parts'][0]['element']['element'][k] for k in ('lo','hi')})
    for name, delta in [('project', 0), ('repair', 1)]:
        q = dict(flat, fail_at=sum(xs)+delta)
        blob = canonical(tuple(xs))
        oracle_check(q, seed, blob, None if delta else [xs])
        yield name, dict(op='replay', program=q, blob=blob), expected(q, xs, bool(delta))


def campaign(seed):
    rows = examples(seed)
    cases = [[(step, req, ref.encode(result)) for step, req, result in probes(**row)] for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1483001, __doc__)
