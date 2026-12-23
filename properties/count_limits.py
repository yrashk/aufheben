"""Keep a recorded count small and move the maximum across a division boundary."""
from contextlib import redirect_stderr
from io import StringIO
import hashlib
import json

from counted_replay import expected_nodes, oracle_check
from list_prefix import canonical
from marker_chain import run_campaign
import reference as ref


def examples(seed):
    rows = [(65, [2, 1, 32]), (66, [2, 1, 33]),
            (1024, [3, 341, 0, 2]), (1025, [5, 0, 1, 0, 0, 205]),
            (2**31-1, [2, 2**30-1, 1])]

    def draw(tc):
        edge = tc.draw(ref.g.sampled_from([65, 1024, 32768, 65536, 2**30]))
        hi = edge + tc.draw(ref.g.integers(-3, 3))
        n = tc.draw(ref.g.integers(2, 12))
        limit = hi // n
        xs = [tc.draw(ref.g.integers(0, limit-1)) for _ in range(n)]
        xs[tc.draw(ref.g.integers(0, n-1))] = limit
        rows.append((hi, [n] + xs))

    ref.h.run(draw, seed=seed, test_cases=24, database=None, phases=[ref.h.Phase.generate])
    rows = list({(hi, tuple(xs)): (hi, xs) for hi, xs in rows}.values())[:20]
    if len(rows) != 20:
        raise ValueError('incomplete count limits')
    return rows


def verify_nonfailure(program, blob, expected, *, complete):
    # The public replay exception covers both passing and interrupted callbacks.
    attempts, results = [], []

    def run(tc):
        attempts.append([])
        results.append(ref.draw(tc, program, attempts[-1]))
        if program['fail_at'] <= results[-1] <= program.get('fail_through', results[-1]):
            raise AssertionError('unexpected failing predicate')

    with redirect_stderr(StringIO()):
        try:
            ref.h.run(run, seed=0, database=None, reproduce_blob=blob)
        except ref.h.DidNotReproduce:
            if attempts and all(xs == expected for xs in attempts) and results == (
                    [expected[0]] * len(attempts) if complete else []):
                return
    raise ValueError(('unexpected replay progress', program, attempts, results))


def chain(hi, xs):
    n = xs[0]
    boundary = hi - hi % n
    if n != len(xs)-1 or max(xs[1:]) != hi // n or boundary <= n:
        raise ValueError('expected an element exactly at the shared maximum')
    # The extra element is legal as a plain draw but exceeds the shared
    # allowance. It must disappear from the worker's first recording.
    full = canonical(tuple(xs + [hi]))
    plain = dict(kind='counted', lo=0, hi=hi, sized=False, fail_at=n)
    shared = dict(plain, sized=True)
    cut = dict(kind='list', lo=0, hi=hi, minimum=n, maximum=n, fail_at=sum(xs[:-1]))
    saved = full
    steps = []
    for name, program, taken in [
        ('restore', plain, xs),
        ('share', shared, xs),
        ('floor', dict(shared, hi=boundary), xs),
        ('raise', dict(shared, fail_at=n+1), xs),
        ('unshare', dict(plain, hi=boundary-1), xs),
        ('narrow', dict(shared, hi=boundary-1), None),
        ('restart', shared, xs),
        ('cut', cut, xs[:-1]),
        ('missing', shared, None),
    ]:
        source = full if name == 'restart' else saved
        target = None
        if taken is None:
            verify_nonfailure(program, source, xs[:-1] if name == 'missing' else xs[:xs.index(hi // n, 1)],
                              complete=False)
        else:
            draws = [taken] if name == 'cut' else taken
            passing = name == 'raise'
            if passing:
                verify_nonfailure(program, source, draws, complete=True)
            else:
                oracle_check(program, 0, source, draws)
            event = dict(phase='final', verdict='pass' if passing else 'fail',
                         draws=draws, choice_nodes=expected_nodes(program, taken))
            saved = canonical(tuple(taken))
            target = dict(trace=[event], result=dict(blob=saved))
        steps.append((name, dict(op='replay', program=program, blob=source), target))
    return steps


def campaign(seed):
    rows = [([hi, xs], chain(hi, xs)) for hi, xs in examples(seed)]
    return rows, hashlib.sha256(json.dumps(rows, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 8423211, __doc__)
