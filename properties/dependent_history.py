"""Follow a dependent interval through copying, filtering and replay."""
import hashlib
import json

from affine_history import oracle_check, ref, run_campaign
from list_prefix import canonical
from oracle import validate_dependent


def examples(seed):
    rows = []

    def draw(tc):
        width = tc.draw(ref.g.sampled_from([4, 17, 127, 255, 256, 257, 1024]))
        anchor = tc.draw(ref.g.sampled_from([0, -(2**53), 2**53, 1, -128]))
        lo = anchor - tc.draw(ref.g.integers(0, width))
        p = dict(kind='dependent', lo=lo, hi=lo+width)
        inner = tc.draw(ref.g.integers(0, 2**32-1))
        budget = tc.draw(ref.g.integers(11, 23))
        divisor = tc.draw(ref.g.sampled_from([2, 3]))
        tc.assume(all(r['program'] != p for r in rows))
        trace = ref.record(p, inner, budget=11)['trace']
        a, b, x = trace[9]['draws']
        u, v, y = trace[10]['draws']
        tc.assume(a != b and u == v == y and y in (a, b) and x != y)
        tc.assume(any((e['draws'][0] % divisor == 0) != (e['draws'][2] % divisor == 0)
                      for e in trace[:10]))
        rows.append(dict(program=p, seed=inner, budget=budget, divisor=divisor))

    ref.h.run(draw, seed=seed, test_cases=10, database=None, phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much])
    if len(rows) != 10:
        raise ValueError('incomplete dependent campaign')
    return rows


def validate(p, result, budget):
    passed = 0
    for e in result['trace']:
        validate_dependent(p, e)
        reject = e['draws'][2] % p.get('multiple_of', 1) != 0
        if passed >= budget or e['phase'] != 'generate' or e['verdict'] != ('reject' if reject else 'pass'):
            raise ValueError('wrong dependent predicate or budget')
        passed += not reject
    if passed != budget or result['result'] != dict(status='pass'):
        raise ValueError('wrong termination')


def probes(program, seed, budget, divisor):
    runs = {}
    for name, p, n in [('before_copy', program, 10), ('copy', program, budget),
                       ('filtered', dict(program, multiple_of=divisor, suppress_filter=True), budget)]:
        result = ref.record(p, seed, budget=n)
        validate(p, result, n)
        runs[name] = result['trace']
        yield name, dict(program=p, seed=seed, budget=n), result
    if runs['copy'][:10] != runs['before_copy']:
        raise ValueError('copy changed earlier callbacks')
    for original, filtered in zip(runs['before_copy'], runs['filtered'][:10], strict=True):
        if original['choice_nodes'] != filtered['choice_nodes']:
            raise ValueError('filter changed fresh choices')
    a, b, x = runs['copy'][9]['draws']
    u, v, y = runs['copy'][10]['draws']
    if a == b or u != v or y != u or y not in (a, b) or x == y:
        raise ValueError('missing dependent collapse')
    for name, xs, repaired in [('original', [a,b,x], False), ('reverse', [b,a,x], False),
                               ('repair', [a,b,x], True), ('collapsed', [y,y,y], False)]:
        z = xs[-1]
        q = dict(program, fail_at=z+int(repaired))
        blob = canonical(tuple(xs))
        oracle_check(q, seed, blob, None if repaired else xs)
        source = runs['copy'][10 if name == 'collapsed' else 9]
        nodes = source['choice_nodes'].copy()
        if name == 'reverse':
            nodes[0], nodes[1] = nodes[1], nodes[0]
        event = dict(draws=xs, choice_nodes=nodes, phase='final', verdict='pass' if repaired else 'fail')
        validate_dependent(q, event)
        yield name, dict(op='replay', program=q, blob=blob), dict(trace=[event], result=dict(blob=blob))


def campaign(seed):
    rows = examples(seed)
    cases = [list(probes(**row)) for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1479001, __doc__)
