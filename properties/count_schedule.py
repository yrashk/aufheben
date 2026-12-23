"""Change the element domain and budget around the tenth passing count."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys

from counted_replay import validate_history
from matrix import h, oracle, ref, run_matrix


def programs(seed):
    rows = [(0, 8, 1, 16), (1, 32, 33, 11), (2**64-1, 7, 2, 15)]

    def draw(tc):
        hi = tc.draw(ref.g.integers(1, 32))
        divisor = tc.draw(ref.g.integers(1, min(5, hi+1)))
        rows.append((seed ^ tc.draw(ref.g.integers(0, 2**64-1)), hi, divisor,
                     tc.draw(ref.g.integers(11, 24))))

    h.run(draw, seed=seed, test_cases=8, database=None, phases=[h.Phase.generate])
    if len(rows) != 11:
        raise ValueError('missing schedules')
    return rows


def validate(p, budget, run):
    validate_history(p, run)
    passed = rejected = 0
    result = None
    for event in run['trace']:
        if result or event['phase'] != 'generate' or event['verdict'] not in ('pass', 'reject'):
            raise ValueError('unexpected callback')
        if event['verdict'] == 'pass':
            passed += 1
        else:
            rejected += 1
        if passed < 10 and rejected >= 50:
            result = dict(status='health_check', check='filter_too_much')
        elif passed == budget or rejected > 458 + 100*passed:
            result = dict(status='pass' if passed else 'unsatisfiable')
    if result != run['result'] or result is None:
        raise ValueError('incorrect stop')


def schedule(seed, hi, divisor, full):
    prefixes = []
    for sized in (False, True):
        p = dict(kind='counted', lo=0, hi=hi, sized=sized)
        if divisor > 1:
            p['multiple_of'] = divisor
        runs = []
        for label, budget in [('one', 1), ('ten', 10), ('extended', full)]:
            run = oracle.record(p, seed, budget)
            validate(p, budget, run)
            runs.append(run['trace'])
            if run['result']['status'] == 'health_check':
                label = 'health'
            elif divisor > 1:
                label += '-filtered'
            yield label, ref.encode(dict(program=p, seed=seed, budget=budget)), ref.encode(
                dict(trace=run['trace'], result=run['result']))
        one, ten, extended = runs
        if ten[0]['draws'] != [0] or extended[:len(ten)] != ten:
            raise ValueError('unstable prefix')
        # The first random child is identical even if it is rejected. Budget
        # one can run longer because it has no initial passing zero.
        if one[0] != ten[1]:
            raise ValueError('different first child')
        prefixes.append([e['draws'][0] for e in ten])
    if prefixes[0] != prefixes[1]:
        raise ValueError('suffix changed fresh counts')


def examples(seed):
    return [case for row in programs(seed) for case in schedule(*row)]


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--worker', nargs=2, action='append', metavar=('ID','COMMAND'), required=True)
    ap.add_argument('--out', type=Path, required=True)
    ap.add_argument('--seed', type=int, default=8423241)
    args = ap.parse_args()
    data = dict(hegeltest=h.__version__, libhegel=h._native.version(), seed=args.seed,
                revision=subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip(),
                workers={})
    cases = examples(args.seed)
    data['sha256'] = hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()
    return run_matrix(args, data, cases)


if __name__ == '__main__':
    sys.exit(main())
