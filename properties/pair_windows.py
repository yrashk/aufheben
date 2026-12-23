"""Tighten a sum window to delay failure without moving its minimum."""
import hashlib
import json

from affine_history import run_campaign
from counted_replay import oracle_check
from mixed_campaign import payload
from pair_replay import body
import oracle
import reference as ref


def examples(seed):
    rows = [(0, 9, 10, 11, 6)]

    def draw(tc):
        inner = tc.draw(ref.g.integers(0, 2**32-1))
        hi = tc.draw(ref.g.sampled_from([5, 9, 11, 31, 127, 128, 255, 256, 32768]))
        budget = tc.draw(ref.g.integers(4, 14))
        base = dict(kind='list', lo=0, hi=hi, minimum=2, maximum=2)
        trace = oracle.record(base, inner, budget)['trace']
        sums = [sum(e['draws'][0]) for e in trace]
        last = sums[-1]
        # Require a previous overshoot and space to improve the final draw.
        tc.assume(max(sums) > last > 1 and last not in sums[:-1])
        lower = max(x for x in sums if x < last) + 1
        upper = min(x for x in sums if x > last) - 1
        tc.assume(lower < last)
        start = tc.draw(ref.g.integers(lower, last-1))
        stop = tc.draw(ref.g.integers(last, upper))
        rows.append((inner, hi, start, stop, budget))

    ref.h.run(draw, seed=seed, test_cases=12, database=None, phases=[ref.h.Phase.generate])
    if len(set(rows)) != 13:
        raise ValueError('incomplete pair windows')
    return rows


def probes(seed, hi, start, stop, budget):
    narrow = dict(kind='list', lo=0, hi=hi, minimum=2, maximum=2,
                  fail_at=start, fail_through=stop)
    wide = dict(narrow, fail_through=2*hi)
    target = [max(0, start-hi), min(hi, start)]
    runs = []
    for name, p, size in [('wide', wide, budget), ('short', narrow, budget-1),
                          ('narrow', narrow, budget)]:
        run = oracle.record(p, seed, size)
        runs.append(run)
        yield name, dict(program=p, seed=seed, budget=size), run
    early, prefix, late = runs
    if prefix['result'] != {'status': 'pass'} or prefix['trace'] != late['trace'][:budget-1]:
        raise ValueError('the narrow failure must be on the last draw')
    i = next(j for j, e in enumerate(early['trace']) if e['verdict'] == 'fail')
    if not (i < budget-1 and early['trace'][:i] == prefix['trace'][:i] and
            dict(early['trace'][i], verdict='pass') == prefix['trace'][i] and
            sum(prefix['trace'][i]['draws'][0]) > stop):
        raise ValueError('missing overshoot')
    for run in (early, late):
        if run['result']['draws'] != [target] or payload(run['result']['blob']) != body(target):
            raise ValueError(('wrong minimum or tape', target, run['result']))
    if early['result'] != late['result']:
        raise ValueError('different recordings')
    blob = late['result']['blob']
    for name, p, verdict in [('reopen', wide, 'fail'), ('raise', dict(narrow, fail_at=start+1), 'pass')]:
        oracle_check(p, seed, blob, [target] if verdict == 'fail' else None)
        event = dict(late['trace'][-1], verdict=verdict)
        yield name, dict(op='replay', program=p, blob=blob), dict(trace=[event], result=dict(blob=blob))


def campaign(seed):
    rows = examples(seed)
    cases = [list(probes(*row)) for row in rows]
    digest = hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()
    return rows, cases, digest


if __name__ == '__main__':
    run_campaign(campaign, 8423191, __doc__)
