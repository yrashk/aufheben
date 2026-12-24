"""Intersect two assumptions before testing an affine failure window."""
import hashlib
import json
import math

from affine_history import difference, oracle_check, ref, run_campaign


def programs(seed, *, shifted=False):
    rows = []

    def draw(tc):
        d = tc.draw(ref.g.sampled_from([3, 5, 7]))
        scale = tc.draw(ref.g.sampled_from([-11, -1, 5, 11]))
        tc.assume(math.gcd(scale, d) == 1)
        offset = 2*d*tc.draw(ref.g.integers(-12, 12))
        inner = tc.draw(ref.g.integers(0, 2**32-1))
        width = tc.draw(ref.g.integers(60, 600))
        anchor = tc.draw(ref.g.integers(1, 100))
        sign = (-1, 1)[len(rows) % 2]
        start = anchor if len(rows) % 4 < 2 else -width
        lo, hi = sorted([sign*start, sign*(width+anchor)])
        bound = anchor+tc.draw(ref.g.integers(2, width//2))
        a, b = sorted([sign*bound, sign*(width+anchor)])
        p = dict(kind='integer', lo=lo, hi=hi, multiple_of=2*d, fail_at=a,
                 fail_through=b, suppress_filter=True)
        if shifted:
            # An admissible raw choice is odd and fails divisibility by d.
            residue = tc.draw(ref.g.sampled_from([r for r in range(1, 2*d, 2) if r != d]))
            tc.assume(scale != 1 or offset != 0)
            p.update(kind='affine', scale=1, offset=-residue, fail_at=a-residue,
                     fail_through=b-residue)
        trace = ref.record(p, inner, budget=10)['trace']
        gen = [e for e in trace if e['phase'] == 'generate']
        valid = sum(e['verdict'] != 'reject' for e in gen)
        tc.assume(valid >= 3 and gen[-1]['verdict'] == 'fail')
        probes = [e for e in trace if e['phase'] == 'shrink']
        tc.assume(any(e['accepted'] for e in probes) and any(e['verdict'] == 'reject' for e in probes))
        # Both omissions must change a generation verdict.
        xs = [e['draws'][0] for e in gen]
        tc.assume(any(x % 2 and not x % d for x in xs) and any(x % d and not x % 2 for x in xs))
        rows.append(dict(program=p, seed=inner, budget=valid, scale=scale, offset=offset))

    ref.h.run(draw, seed=seed, test_cases=12, database=None, phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much])
    if len(rows) != 12:
        raise ValueError('incomplete joint filters')
    return rows


def probes(program, seed, budget, scale, offset):
    base = ref.record(program, seed, budget=budget)
    yield 'combined', dict(program=program, seed=seed, budget=budget), base
    split = dict(program, multiple_of=program['multiple_of']//2, even_only=True)
    # Remove the failure predicate while retaining both assumptions.
    generation = {k:v for k,v in split.items() if k not in ('fail_at','fail_through')}
    run = ref.record(generation, seed, budget=budget)
    prefix = [dict(e, verdict='pass') if e['verdict']=='fail' else e
              for e in base['trace'] if e['phase']=='generate']
    if run['trace'] != prefix or run['result'] != dict(status='pass'):
        raise ValueError('removing the predicate changed generation')
    yield 'generate', dict(program=generation, seed=seed, budget=budget), run
    a, b = sorted(scale*program[k]+offset for k in ('fail_at', 'fail_through'))
    mapped = dict(split, kind='affine', scale=scale,
                  offset=scale*program.get('offset', 0)+offset, fail_at=a, fail_through=b)
    blob = base['result']['blob']
    for name, p, m, c in [('split', split, 1, 0), ('mapped', mapped, scale, offset)]:
        full = ref.record(p, seed, budget=budget)
        expected = []
        for event in base['trace']:
            x, = event['draws']
            if 'offset' in program and event['choice_nodes'] is not None:
                raw = event['choice_nodes'][0]['value']
                if x != raw+program['offset']:
                    raise ValueError('lost source choice')
                if event['verdict'] != 'reject' and (raw%2 == 0 or raw%p['multiple_of'] == 0):
                    raise ValueError('raw choice also satisfied an assumption')
            y = m*x+c
            verdict = ('reject' if y%2 or y%p['multiple_of'] else
                       'fail' if p['fail_at'] <= y <= p['fail_through'] else 'pass')
            expected.append(dict(event, draws=[y], verdict=verdict))
        if difference(expected, full['trace']) or full['result']['blob'] != blob:
            raise ValueError('intersection changed the underlying trace')
        cut = [i+1 for i,e in enumerate(expected) if e['phase']=='generate' and e['verdict']=='pass'][-1]
        short = ref.record(p, seed, budget=budget-1)
        if short['trace'] != expected[:cut] or short['result'] != dict(status='pass'):
            raise ValueError('wrong valid budget')
        yield name+'_short', dict(program=p, seed=seed, budget=budget-1), short
        yield name, dict(program=p, seed=seed, budget=budget), full
    for name, q, verdict in [('replay', mapped, 'fail'), ('repair', dict(mapped, fail_at=b+1, fail_through=b+2), 'pass')]:
        oracle_check(q, seed, blob, full['result']['draws'] if verdict == 'fail' else None)
        event = dict(full['trace'][-1], verdict=verdict)
        yield name, dict(op='replay', program=q, blob=blob), dict(trace=[event], result=dict(blob=blob))


def campaign(seed):
    rows = programs(seed)
    cases = [list(probes(**r)) for r in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1502603, __doc__)
