"""Change the first callback and the failure rule around an empty minimum."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess

from counted_replay import validate_history, raw
from matrix import h, oracle, ref, run_matrix


def programs(seed):
    rows = [(0, hi, False, 2, 2) for hi in (0, 1, 5, 16, 17, 65)]
    rows += [(2**64-1, 32, True, 5, 11), (0, 8, True, 2, 10)]

    def draw(tc):
        hi = tc.draw(ref.g.integers(1, 65))
        rows.append((tc.draw(ref.g.integers(0, 2**64-1)) ^ seed, hi,
                     tc.draw(ref.g.booleans()), tc.draw(ref.g.integers(2, 6)),
                     tc.draw(ref.g.integers(2, 33))))

    h.run(draw, seed=seed, test_cases=8, database=None, phases=[h.Phase.generate])
    if len(rows) != 16:
        raise ValueError('missing count examples')
    return rows


def validate(p, budget, run):
    validate_history(p, run)
    trace = run['trace']
    first = trace[0]
    if first['phase'] != 'generate' or (budget > 1 and first['draws'] != [0]):
        raise ValueError('wrong first callback')
    if first['verdict'] != 'fail':
        if (budget != 1 or first['verdict'] != 'pass' or len(trace) != 1
                or run['result'] != dict(status='pass')):
            raise ValueError('unexpected pass')
        return
    if run['result'] != dict(status='fail', draws=[0], blob=raw([0])):
        raise ValueError('missing empty failure')
    if trace[1:6] != [dict(first, phase='unreported', choice_nodes=None)] * 5:
        raise ValueError('wrong repeat history')
    probes = trace[6:-1]
    if any(e['phase'] != 'shrink' for e in probes):
        raise ValueError('unexpected phase')
    # With an empty starting tape, a larger count requires a fresh suffix.
    # Only the two endpoint probes get a continuation allowance.
    if first['draws'] == [0]:
        hi = p['hi']
        expected = [(n, min(n, 16)) for n in sorted({1, hi}) if 0 < n <= hi]
        expected += [(n, 0) for n in range(2, min(6, hi))] * 6
        if ([(e['draws'][0], len(e['draws'])-1) for e in probes] != expected
                or any(e['accepted'] for e in probes)):
            raise ValueError('wrong continuation schedule')


def cycle(seed, hi, sized, divisor, budget):
    p = dict(kind='counted', lo=0, hi=hi, sized=sized, fail_at=0, fail_through=hi)
    histories = []
    for label, program, count in [
        ('random', p, 1), ('empty', p, budget),
        ('filtered', dict(p, fail_through=0, multiple_of=divisor), budget),
        ('only-zero', dict(p, fail_through=0), 1),
    ]:
        run = oracle.record(program, seed, count)
        validate(program, count, run)
        histories.append(run['trace'])
        yield label, ref.encode(dict(program=program, seed=seed, budget=count)), ref.encode(
            dict(trace=run['trace'], result=run['result']))
    random, empty, filtered, narrow = histories
    if random[0]['draws'] != narrow[0]['draws']:
        raise ValueError('predicate changed first draw')
    def observations(trace):
        return [{k: v for k, v in e.items() if k != 'verdict'} for e in trace]

    if observations(empty) != observations(filtered):
        raise ValueError('filter changed probes')


def examples(seed):
    return [case for row in programs(seed) for case in cycle(*row)]


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--worker', nargs=2, action='append', metavar=('ID','COMMAND'), required=True)
    ap.add_argument('--out', type=Path, required=True)
    ap.add_argument('--seed', type=int, default=8423251)
    args = ap.parse_args()
    data = dict(hegeltest=h.__version__, libhegel=h._native.version(), seed=args.seed,
                revision=subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip(),
                workers={})
    cases = examples(args.seed)
    data['sha256'] = hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()
    return run_matrix(args, data, cases)


if __name__ == '__main__':
    raise SystemExit(main())
