"""Switch from packet length to the sum of its readings on the same recording."""
from contextlib import redirect_stderr
import hashlib
from io import StringIO
import json

from counted_replay import expected_nodes, oracle_check
from list_prefix import canonical
from marker_chain import run_campaign
import reference as ref


def examples(seed):
    rows = [(8, [2, 3, 4, 8]), (4, [0, 4]), (6, [3, 0, 0, 0, 6]),
            (10, [3, 2, 1, 0, 5])]

    def draw(tc):
        n = tc.draw(ref.g.integers(1, 10))
        cap = tc.draw(ref.g.integers(2, 127))
        hi = n * cap + tc.draw(ref.g.integers(0, n-1))
        readings = [tc.draw(ref.g.integers(0, cap)) for _ in range(n)]
        readings[tc.draw(ref.g.integers(0, n-1))] = cap
        rows.append((hi, [n, *readings, tc.draw(ref.g.integers(1, hi))]))

    ref.h.run(draw, seed=seed, test_cases=12, database=None, phases=[ref.h.Phase.generate])
    if len(rows) != 16:
        raise ValueError('incomplete totals')
    return rows


def verify(p, blob, taken, verdict):
    if verdict == 'fail':
        oracle_check(p, 0, blob, taken)
        return
    # DidNotReproduce alone also covers malformed and truncated input.
    attempts = []

    def prop(tc):
        draws = []
        value = ref.draw(tc, p, draws)
        outcome = 'reject' if value % p.get('multiple_of', 1) else (
            'fail' if p['fail_at'] <= value <= p.get('fail_through', value) else 'pass')
        attempts.append((draws, value, outcome))
        tc.assume(outcome != 'reject')

    with redirect_stderr(StringIO()):
        try:
            ref.h.run(prop, seed=0, database=None, reproduce_blob=blob)
        except ref.h.DidNotReproduce:
            if attempts and all(row == (taken, sum(taken[1:]), verdict) for row in attempts):
                return
    raise ValueError(('wrong replay outcome', p, attempts))


def chain(hi, xs):
    n, *readings = xs[:-1]
    if len(readings) != n or not xs[-1] or any(x > hi // n for x in readings):
        raise ValueError('expected a counted packet and one spare reading')
    total = sum(readings)
    before = dict(kind='counted', lo=0, hi=hi, sized=False, fail_at=n, fail_through=n)
    exact = dict(before, kind='counted-sum', fail_at=total, fail_through=total)
    shared = dict(exact, sized=True)
    saved = canonical(tuple(xs))
    taken = xs[:-1]
    consumed = canonical(tuple(taken))
    steps = []
    for name, p, verdict in [
        ('restore', before, 'fail'),
        ('switch', dict(before, kind='counted-sum'), 'fail' if total == n else 'pass'),
        ('exact', exact, 'fail'),
        ('raise', dict(exact, fail_at=total+1, fail_through=total+1), 'pass'),
        ('share', shared, 'fail'),
        ('multiple', dict(shared, multiple_of=max(2, total)), 'fail'),
        ('filter', dict(shared, multiple_of=total+1), 'reject' if total else 'fail'),
        ('restart', shared, 'fail'),
    ]:
        if name == 'restart':
            saved = canonical(tuple(xs))
        verify(p, saved, taken, verdict)
        event = dict(phase='final', verdict=verdict, draws=taken, choice_nodes=expected_nodes(p, taken))
        result = None if verdict == 'reject' else dict(trace=[event], result=dict(blob=consumed))
        steps.append((name, dict(op='replay', program=p, blob=saved), result))
        saved = consumed
    return steps


def campaign(seed):
    rows = [([hi, xs], chain(hi, xs)) for hi, xs in examples(seed)]
    return rows, hashlib.sha256(json.dumps(rows, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 8423291, __doc__)
