"""Shift a wide failure window into each of two disjoint rejection classes."""
import hashlib
import json

from affine_history import oracle_check, ref, run_campaign


def programs(seed):
    rows = []

    def draw(tc):
        inner = tc.draw(ref.g.integers(0, 2**32-1))
        budget = tc.draw(ref.g.integers(2, 11))
        width = tc.draw(ref.g.integers(8, 500))
        anchor = tc.draw(ref.g.integers(1, 40))
        bits = tc.draw(ref.g.sampled_from([67, 127, 173, 191]))
        factor = tc.draw(ref.g.integers(2, 20))
        sign = (-1, 1)[len(rows) % 2]
        divisor = 2**bits-1
        scale = sign * 2 * divisor * (2**193 + factor)
        lo, hi = sorted([sign*anchor, sign*(anchor+width)])
        p = dict(kind='affine', lo=lo, hi=hi, scale=scale, offset=0,
                 even_only=True, multiple_of=divisor,
                 fail_at=(anchor+1)*abs(scale), fail_through=(anchor+width)*abs(scale))
        tc.assume(all(r['seed'] != inner for r in rows))
        tc.assume(any(e.get('accepted') for e in ref.record(p, inner, budget=budget)['trace']))
        rows.append(dict(seed=inner, budget=budget, program=p))

    ref.h.run(draw, seed=seed, test_cases=4, database=None, phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much])
    return rows


def probes(program, seed, budget):
    p = program
    base = ref.record(p, seed, budget=budget)
    blob = base['result']['blob']
    target = p['fail_at']
    if base['result']['draws'] != [target] or not any(e.get('accepted') for e in base['trace']):
        raise ValueError('missed reduction to the closest endpoint')
    yield 'open', dict(program=p, seed=seed, budget=budget), base
    for name, q, verdict in [('replay', p, 'fail'),
                              ('repair', dict(p, fail_at=target+1), 'pass')]:
        oracle_check(q, seed, blob, [target] if verdict == 'fail' else None)
        final = dict(base['trace'][-1], verdict=verdict)
        yield name, dict(op='replay', program=q, blob=blob), dict(trace=[final], result=dict(blob=blob))

    stream = None
    for name, bias in [('odd', p['multiple_of']), ('residue', 2)]:
        for suppress in (True, False):
            q = dict(p, offset=bias, suppress_filter=suppress,
                     fail_at=target+bias, fail_through=p['fail_through']+bias)
            run = ref.record(q, seed, budget=budget)
            expected = dict(status='unsatisfiable') if suppress else dict(status='health_check', check='filter_too_much')
            events = run['trace']
            if run['result'] != expected or len(events) != (459 if suppress else 50):
                raise ValueError('incorrect termination')
            nodes = [e['choice_nodes'] for e in events]
            if stream is None:
                stream = nodes
            if nodes != stream[:len(nodes)] or nodes[0] != base['trace'][0]['choice_nodes']:
                raise ValueError('changed raw stream')
            if not any(q['fail_at'] <= e['draws'][0] <= q['fail_through'] for e in events):
                raise ValueError('missed potential failure')
            for e in events:
                x = e['choice_nodes'][0]['value']
                y, = e['draws']
                if (e['phase'] != 'generate' or e['verdict'] != 'reject' or y != x*p['scale']+bias
                        or (bool(y % 2), bool(y % p['multiple_of'])) != (name == 'odd', name == 'residue')):
                    raise ValueError('wrong assumption or failure window')
            yield name+('_empty' if suppress else '_strict'), dict(program=q, seed=seed, budget=budget), run


def campaign(seed):
    rows = programs(seed)
    cases = [[(n, ref.encode(q), ref.encode(r)) for n,q,r in probes(**row)] for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1504301, __doc__)
