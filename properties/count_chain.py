"""Reinterpret a fixed list as a counted sequence, then change its domain."""
import hashlib
import json

from counted_replay import expected_nodes, oracle_check
from list_prefix import canonical
from marker_chain import run_campaign
import reference as ref


def examples(seed):
    rows = [[2, 1, 5]]

    def draw(tc):
        n = tc.draw(ref.g.integers(2, 10))
        k = tc.draw(ref.g.sampled_from([2, 5, 127, 128, 255, 256, 32768]))
        values = [tc.draw(ref.g.integers(0, k-1)) for _ in range(n)]
        values[tc.draw(ref.g.integers(0, n-1))] = k
        rows.append([n] + values)

    ref.h.run(draw, seed=seed, test_cases=15, phases=[ref.h.Phase.generate], database=None)
    if len(rows) != 16:
        raise ValueError('incomplete count sample')
    return rows


def chain(xs):
    n, *elements = xs
    hi = n * max(elements)
    full = xs + [hi]
    fixed = dict(kind='list', minimum=n+2, maximum=n+2, lo=0, hi=hi, fail_at=sum(full))
    sized = dict(kind='counted', lo=0, hi=hi, sized=True, fail_at=n)
    start = canonical(tuple(full))
    saved = start
    steps = []
    for name, p, taken in [
        ('restore', fixed, full),
        ('sized', sized, xs),
        ('plain', dict(sized, sized=False), xs),
        ('raise', dict(sized, fail_at=n+1), xs),
        ('cut', dict(fixed, minimum=n, maximum=n, fail_at=sum(xs[:-1])), xs[:-1]),
        ('missing', sized, None),
        ('restart', sized, xs),
        ('narrow', dict(sized, hi=hi-1), None),
    ]:
        source = start if name == 'restart' else saved
        target = None
        if taken is None:
            oracle_check(p, 0, source, None)
        else:
            grouped = p['kind'] == 'list'
            draws = [taken] if grouped else taken
            passing = name == 'raise'
            oracle_check(p, 0, source, None if passing else draws)
            nodes = expected_nodes(p, taken)
            event = dict(phase='final', verdict='pass' if passing else 'fail',
                         draws=draws, choice_nodes=nodes)
            saved = canonical(tuple(taken))
            target = dict(trace=[event], result=dict(blob=saved))
        steps.append((name, dict(op='replay', program=p, blob=source), target))
    return steps


def campaign(seed):
    rows = [(xs, chain(xs)) for xs in examples(seed)]
    return rows, hashlib.sha256(json.dumps(rows, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 8423201, __doc__)
