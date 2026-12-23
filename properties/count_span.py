"""Replay long mixed-width counts, change the share, then retain a short prefix."""
import hashlib
import json

from count_limits import verify_nonfailure
from counted_replay import expected_nodes, oracle_check, raw
from list_prefix import canonical
from marker_chain import run_campaign
from pair_replay import body
import reference as ref


def examples(seed):
    # (count, number of two-byte readings, motif, phase)
    rows = [(127, 1, [2, 3], 0), (128, 2, [1, 0], 1),
            (255, 88, [1, 7, 45], 3), (584, 60, [127, 9, 2], 9),
            (1024, 1012, [1, 5, 3], 11)]

    def draw(tc):
        n = tc.draw(ref.g.integers(256, 1024))
        wide = tc.draw(ref.g.integers(1, min(n-1, 8192-12-7*n)))
        motif = tc.draw(ref.g.lists(ref.g.integers(0, 127), min_size=2, max_size=13))
        phase = tc.draw(ref.g.integers(0, n-1))
        rows.append((n, wide, motif, phase))

    ref.h.run(draw, seed=seed, test_cases=5, database=None, phases=[ref.h.Phase.generate])
    if len(rows) != 10:
        raise ValueError('missing span examples')
    return rows


def chain(n, wide, motif, phase):
    values = [motif[i % len(motif)] + 128 * ((i + phase) % n < wide) for i in range(n)]
    xs = [n] + values
    if len(body(xs)) != 11 + (n >= 128) + 7*n + wide or not 1 <= wide < n:
        raise ValueError('wrong integer widths')
    return replay_steps(xs)


def replay_steps(xs):
    n, *values = xs
    peak = max(values)
    hi = n*peak
    p = dict(kind='counted', lo=0, hi=hi, sized=True, fail_at=n)
    full = canonical(tuple(xs))
    short = [1, values[0]]
    # Retain the entire suffix when editing the count, then require it to disappear.
    edited = raw([1] + values)
    steps = []
    for name, program, source, taken in [
        ('restore', p, raw(xs), xs),
        ('raise', dict(p, fail_at=n+1), full, xs),
        ('narrow', dict(p, hi=hi-1), full, None),
        ('restart', dict(p, fail_at=1), edited, short),
        ('trim', dict(p, fail_at=1, hi=max(1, values[0])), canonical(tuple(short)), short),
    ]:
        target = None
        if taken is None:
            verify_nonfailure(program, source, xs[:xs.index(peak, 1)], complete=False)
        else:
            passing = name == 'raise'
            if passing:
                verify_nonfailure(program, source, taken, complete=True)
            else:
                oracle_check(program, 0, source, taken)
            event = dict(phase='final', verdict='pass' if passing else 'fail',
                         draws=taken, choice_nodes=expected_nodes(program, taken))
            target = dict(trace=[event], result=dict(blob=canonical(tuple(taken))))
        steps.append((name, dict(op='replay', program=program, blob=source), target))
    return steps


def campaign(seed):
    rows = [(args, chain(*args)) for args in examples(seed)]
    return rows, hashlib.sha256(json.dumps(rows, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 8423231, __doc__)
