"""Keep one reading and change its allowed range without changing the count."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import subprocess

from counted_replay import validate_history, raw
from matrix import h, oracle, ref, run_matrix


def programs(seed):
    # Same opening values with different bounds, nonzero prefix, no failure,
    # and a delayed first failure after the runner starts copying choices.
    rows = [(2, 4, 2), (0, 4, 2), (6, 4, 1), (1, 10, 24)]

    def draw(tc):
        rows.append((seed ^ tc.draw(ref.g.integers(0, 2**64-1)),
                     tc.draw(ref.g.integers(2, 10)),
                     tc.draw(ref.g.integers(1, 24))))

    h.run(draw, seed=seed, test_cases=8, database=None, phases=[h.Phase.generate])
    if len(rows) != 12:
        raise ValueError('missing one-reading examples')
    return rows


def validate(p, budget, run):
    validate_history(p, run)
    trace = run['trace']
    generated = [e for e in trace if e['phase'] == 'generate']
    if not generated or trace[:len(generated)] != generated:
        raise ValueError('misplaced generation')
    initial = generated[-1]
    if run['result']['status'] == 'pass':
        if len(trace) != budget or trace != generated:
            raise ValueError('premature stop')
        return generated
    if (len(generated) > budget or initial['verdict'] != 'fail'
            or any(e['verdict'] != 'pass' for e in generated[:-1])
            or run['result'] != dict(status='fail', draws=[1, 0], blob=raw([1, 0]))):
        raise ValueError('wrong failure')
    rest = trace[len(generated):]
    if rest[:5] != [dict(initial, phase='unreported', choice_nodes=None)] * 5:
        raise ValueError('wrong repeats')
    probes = rest[5:-1]
    n, first, *_ = initial['draws']
    if not probes or probes[0]['draws'] != [0] or any(e['phase'] != 'shrink' for e in probes):
        raise ValueError('missing empty probe')
    accepted = [e['draws'] for e in probes if e['accepted']]
    if accepted != ([[1, first]] if n > 1 else []):
        raise ValueError('lost first reading')
    # Count interruptions per requested length independently of their order.
    # Only a change to the surviving reading's bound triggers random repair.
    hi = p['hi']
    rounds = 6 if first == 0 else 12
    expected = Counter()
    for length in range(2, min(6, hi)+1):
        if length not in (2, hi) and (length != n or first):
            expected[length] += rounds
        if p['sized']:
            expected[length] += 5 * rounds
    if Counter(e['draws'][0] for e in probes if e['verdict'] == 'interrupted') != expected:
        raise ValueError('wrong interrupted attempts')
    return generated


def cycle(seed, hi, budget):
    for window, end in [('any', hi), ('exact', 1)]:
        counts = []
        for mode, sized in [('fixed', False), ('shared', True)]:
            p = dict(kind='counted', lo=0, hi=hi, sized=sized, fail_at=1, fail_through=end)
            run = oracle.record(p, seed, budget)
            generated = validate(p, budget, run)
            counts.append([e['draws'][0] for e in generated[:10]])
            yield window+'-'+mode, ref.encode(dict(program=p, seed=seed, budget=budget)), ref.encode(
                dict(trace=run['trace'], result=run['result']))
        if counts[0] != counts[1]:
            raise ValueError('bounds changed a fresh count')


def examples(seed):
    return [case for row in programs(seed) for case in cycle(*row)]


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--worker', nargs=2, action='append', metavar=('ID','COMMAND'), required=True)
    ap.add_argument('--out', type=Path, required=True)
    ap.add_argument('--seed', type=int, default=8423261)
    args = ap.parse_args()
    data = dict(hegeltest=h.__version__, libhegel=h._native.version(), seed=args.seed,
                revision=subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip(),
                workers={})
    cases = examples(args.seed)
    data['sha256'] = hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()
    return run_matrix(args, data, cases)


if __name__ == '__main__':
    raise SystemExit(main())
