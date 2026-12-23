"""Separate a passing singleton from one rejected by a divisibility filter."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess

from count_schedule import validate as validate_nonfailure
from counted_replay import validate_history
from list_prefix import canonical
from matrix import h, oracle, ref, run_matrix


def programs(seed):
    # Coincident opening failures, rejected odd prefix, known zero pair and
    # a shared allowance where two and three readings have the same limit.
    rows = [(1, 4, False, 4, 8), (0, 4, False, 4, 8),
            (2, 4, True, 2, 2), (0, 3, True, 3, 12)]

    def draw(tc):
        hi = tc.draw(ref.g.integers(2, 10))
        rows.append((tc.draw(ref.g.integers(0, 2**64-1)) ^ seed, hi,
                     tc.draw(ref.g.booleans()), tc.draw(ref.g.integers(2, hi)),
                     tc.draw(ref.g.integers(1, 24))))

    h.run(draw, seed=seed, test_cases=8, database=None, phases=[h.Phase.generate])
    if len(rows) != 12:
        raise ValueError('missing pair inputs')
    return rows


def validate(p, budget, run):
    if run['result']['status'] != 'fail':
        validate_nonfailure(p, budget, run)
        return
    validate_history(p, run)
    if p['fail_through'] < 2 or run['result'] != dict(
            status='fail', draws=[2, 0, 0], blob=canonical((2, 0, 0))):
        raise ValueError('wrong pair minimum')
    trace = run['trace']
    generated = [e for e in trace if e['phase'] == 'generate']
    if (not generated or trace[:len(generated)] != generated
            or sum(e['verdict'] == 'pass' for e in generated) >= budget
            or [e['verdict'] for e in generated if e['verdict'] not in ('reject', 'pass')] != ['fail']
            or generated[-1]['verdict'] != 'fail'):
        raise ValueError('invalid failure prefix')
    initial = generated[-1]
    rest = trace[len(generated):]
    if rest[:5] != [dict(initial, phase='unreported', choice_nodes=None)] * 5:
        raise ValueError('wrong repeats')
    probes = rest[5:-1]
    n, a, b, *_ = initial['draws']
    if (len(probes) < 5 or any(e['phase'] != 'shrink' for e in probes)
            or probes[0]['draws'] != [0] or probes[1]['draws'] != [1, a]
            or [e['draws'][0] for e in probes[2:5]] != [1]*3):
        raise ValueError('missing singleton retry')
    expected = [[2, a, b]] if n > 2 else []
    if a and b:
        expected.append([2, 0, 0])
    if [e['draws'] for e in probes if e['accepted']] != expected:
        raise ValueError('wrong retained pair')


def cycle(seed, hi, sized, end, budget):
    base = dict(kind='counted', lo=0, hi=hi, sized=sized, fail_at=2, fail_through=end)
    even = dict(base, multiple_of=2)
    previous = None
    for group, p in [('plain', base), ('even', even), ('lower', dict(even, fail_at=1)),
                     ('excluded', dict(even, fail_at=1, fail_through=1))]:
        run = oracle.record(p, seed, budget)
        validate(p, budget, run)
        history = dict(trace=run['trace'], result=run['result'])
        if group == 'lower' and history != previous:
            raise ValueError('excluded lower endpoint changed history')
        previous = history
        yield group, ref.encode(dict(program=p, seed=seed, budget=budget)), ref.encode(history)


def examples(seed):
    return [case for row in programs(seed) for case in cycle(*row)]


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--worker', nargs=2, action='append', metavar=('ID','COMMAND'), required=True)
    ap.add_argument('--out', type=Path, required=True)
    ap.add_argument('--seed', type=int, default=8423271)
    args = ap.parse_args()
    data = dict(hegeltest=h.__version__, libhegel=h._native.version(), seed=args.seed,
                revision=subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip(),
                workers={})
    cases = examples(args.seed)
    data['sha256'] = hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()
    return run_matrix(args, data, cases)


if __name__ == '__main__':
    raise SystemExit(main())
