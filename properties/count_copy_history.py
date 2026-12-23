"""Copy an element into the count, then replay the consumed prefix or extended suffix."""
import hashlib
import json

from affine_history import oracle_check, ref, run_campaign
from count_schedule import validate
from oracle import record
from list_prefix import canonical


def transition(before, after):
    n, *xs = before
    m, *ys = after
    if len(xs) != n or len(ys) != m or m not in xs or m == n:
        return None
    k = min(n, m)
    if xs[:k] != ys[:k]:
        return None
    return 'grow' if n < m else 'trim'


def examples(seed, direction):
    rows = []

    def draw(tc):
        hi = tc.draw(ref.g.integers(3, 12))
        inner = tc.draw(ref.g.integers(0, 2**32-1))
        budget = tc.draw(ref.g.integers(12, 23))
        divisor = tc.draw(ref.g.sampled_from([2, 3]))
        tc.assume(all((hi, inner) != (r['hi'], r['seed']) for r in rows))
        p = dict(kind='counted-sum', lo=0, hi=hi, fail_at=hi*hi+1, shrink=False)
        trace = record(p, inner, budget=11)['trace']
        tc.assume(transition(trace[9]['draws'], trace[10]['draws']) == direction)
        if direction == 'grow':
            tc.assume(any(trace[10]['draws'][len(trace[9]['draws']):]))
        filtered = record(dict(p, multiple_of=divisor), inner, budget=budget)
        tc.assume(filtered['result']['status'] == 'pass')
        tc.assume(any(e['verdict'] == 'reject' for e in filtered['trace'][:10]))
        rows.append(dict(hi=hi, seed=inner, budget=budget, divisor=divisor))

    ref.h.run(draw, seed=seed, test_cases=6, database=None, phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much])
    if len(rows) != 6:
        raise ValueError('missing count changes')
    return rows


def probes(direction, hi, seed, budget, divisor):
    p = dict(kind='counted-sum', lo=0, hi=hi, fail_at=hi*hi+1, shrink=False)
    traces = {}
    for name, q, n in [('prefix', p, 10), ('extended', p, budget),
                       ('sized', dict(p, sized=True), budget),
                       ('filtered', dict(p, multiple_of=divisor), budget)]:
        run = record(q, seed, budget=n)
        validate(q, n, run)
        traces[name] = run['trace']
        yield direction+'_'+name, dict(program=q, seed=seed, budget=n), run
    prefix = traces['prefix']
    before = prefix[-1]['draws']
    event = traces['extended'][10]
    xs = event['draws']
    if prefix != traces['extended'][:10] or transition(before, xs) != direction:
        raise ValueError('lost copy transition')
    for a, b in zip(prefix, traces['filtered'][:10], strict=True):
        if a['choice_nodes'] != b['choice_nodes']:
            raise ValueError('predicate changed fresh choices')
    consumed = canonical(tuple(xs))
    tape = canonical(tuple([xs[0], *before[1:]])) if direction == 'trim' else consumed
    for name, delta in [('replay', 0), ('repair', 1)]:
        q = dict(p, fail_at=sum(xs[1:])+delta)
        oracle_check(q, seed, tape, None if delta else xs)
        final = dict(event, phase='final', verdict='pass' if delta else 'fail')
        yield direction+'_'+name, dict(op='replay', program=q, blob=tape), dict(trace=[final], result=dict(blob=consumed))


def campaign(seed):
    rows = list(zip(examples(seed, 'grow'), examples(seed+1, 'trim'), strict=True))
    cases = [[probe for direction, row in zip(('grow', 'trim'), pair)
              for probe in probes(direction, **row)] for pair in rows]
    digest = hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()
    return [list(pair) for pair in rows], cases, digest


if __name__ == '__main__':
    run_campaign(campaign, 1482001, __doc__)
