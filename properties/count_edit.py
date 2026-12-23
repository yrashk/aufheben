"""Change only the count while keeping enough values for both readings."""
import hashlib
import json

from count_limits import verify_nonfailure
from counted_replay import expected_nodes, oracle_check
from list_prefix import canonical
from marker_chain import run_campaign
import reference as ref


def examples(seed):
    rows = [(10, [2, 1, 5, 0]), (2, [1, 2, 0])]

    def draw(tc):
        n = tc.draw(ref.g.integers(1, 15))
        unit = tc.draw(ref.g.sampled_from([1, 2, 127, 128, 255, 32768, 2**20]))
        hi = unit * n * (n + 1) + tc.draw(ref.g.integers(0, n-1))
        values = [tc.draw(ref.g.integers(0, hi // (n+1))) for _ in range(n+1)]
        values[tc.draw(ref.g.integers(0, n-1))] = hi // n
        rows.append((hi, [n] + values))

    ref.h.run(draw, seed=seed, test_cases=14, database=None, phases=[ref.h.Phase.generate])
    if len(rows) != 16:
        raise ValueError('incomplete count edits')
    return rows


def chain(hi, xs):
    n, *values = xs
    cap = hi // (n+1)
    peak = max(values)
    if len(values) != n+1 or peak != hi // n or peak <= cap or values[-1] > cap:
        raise ValueError('expected a shared limit crossing in the retained prefix')
    small = xs[:-1]
    large = [n+1] + values
    shared = dict(kind='counted', lo=0, hi=hi, sized=True, fail_at=n, fail_through=n)
    plain = dict(shared, sized=False)
    start = canonical(tuple(xs))
    edited = canonical(tuple(large))
    steps = []
    saved = start
    for name, p, taken, passing in [
        ('restore', shared, small, False),
        ('lower', dict(shared, fail_through=n-1, fail_at=0), small, True),
        ('restart', plain, large, True),
        ('extend', dict(plain, fail_through=n+1), large, False),
        ('fit', dict(shared, hi=peak*(n+1), fail_through=n+1), large, False),
        ('share', shared, None, False),
    ]:
        source = edited if name == 'restart' else saved
        target = None
        if taken is None:
            verify_nonfailure(p, source, large[:large.index(peak, 1)], complete=False)
        else:
            if passing:
                verify_nonfailure(p, source, taken, complete=True)
            else:
                oracle_check(p, 0, source, taken)
            event = dict(phase='final', verdict='pass' if passing else 'fail',
                         draws=taken, choice_nodes=expected_nodes(p, taken))
            saved = canonical(tuple(taken))
            target = dict(trace=[event], result=dict(blob=saved))
        steps.append((name, dict(op='replay', program=p, blob=source), target))
    return steps


def campaign(seed):
    rows = [([hi, xs], chain(hi, xs)) for hi, xs in examples(seed)]
    return rows, hashlib.sha256(json.dumps(rows, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 8423221, __doc__)
