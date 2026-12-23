"""Shrink equal readings together while preserving the count that controls them."""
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
    # One opening failure at each length. Every batch has a repeated
    # reading. For lengths three and four it also equals the count.
    rows = [(s, 10, n, n, n, 1) for n, s in enumerate((275, 3, 8, 1, 14, 0, 4, 16), 3)]

    def draw(tc):
        n = tc.draw(ref.g.integers(3, 10))
        hi = tc.draw(ref.g.integers(n, 10))
        d = tc.draw(ref.g.sampled_from([i for i in range(2, n+1) if n % i == 0]))
        rows.append((seed ^ tc.draw(ref.g.integers(0, 2**64-1)), hi, n,
                     tc.draw(ref.g.integers(n, hi)), d, tc.draw(ref.g.integers(1, 24))))

    h.run(draw, seed=seed, test_cases=8, database=None, phases=[h.Phase.generate])
    if len(rows) != 16:
        raise ValueError('missing group inputs')
    return rows


def validate(p, budget, run, size):
    if run['result']['status'] != 'fail':
        validate_nonfailure(p, budget, run)
        return
    validate_history(p, run)
    minimum = [size] + [0]*size
    if run['result'] != dict(status='fail', draws=minimum, blob=canonical(tuple(minimum))):
        raise ValueError('wrong group minimum')
    trace = run['trace']
    generated = [e for e in trace if e['phase'] == 'generate']
    if (not generated or trace[:len(generated)] != generated or generated[-1]['verdict'] != 'fail'
            or any(e['verdict'] not in ('pass', 'reject') for e in generated[:-1])
            or sum(e['verdict'] == 'pass' for e in generated) >= budget):
        raise ValueError('invalid failure prefix')
    initial = generated[-1]
    rest = trace[len(generated):]
    if rest[:5] != [dict(initial, phase='unreported', choice_nodes=None)] * 5:
        raise ValueError('wrong repeats')
    probes = rest[5:-1]
    if not probes or probes[0]['draws'] != [0] or any(e['phase'] != 'shrink' for e in probes):
        raise ValueError('missing empty probe')
    values = initial['draws'][1:size+1]
    for k in range(1, size):
        block = probes[1+4*(k-1):1+4*k]
        if (len(block) != 4 or block[0]['draws'] != [k]+values[:k]
                or any(len(e['draws']) != k+1 or e['draws'][0] != k or e['accepted'] for e in block)):
            raise ValueError('wrong shorter branch')
    # When the count itself repeats, its group is considered first.
    # Only the readings may disappear at the minimum failing count.
    accepted = [e['draws'] for e in probes if e['accepted']]
    if initial['draws'][0] > size:
        if not accepted or accepted.pop(0) != [size]+values:
            raise ValueError('wrong retained prefix')
    for value in dict.fromkeys([size]+values):
        if value and values.count(value) >= 2:
            values = [0 if x == value else x for x in values]
            if not accepted or accepted.pop(0) != [size]+values:
                raise ValueError('wrong duplicate group')
    # The first individual zero was already tried during coarse probing
    # if no group changed the tape. That cached step has no new callback.
    expected = []
    for i, x in enumerate(values):
        if x:
            values[i] = 0
            if sum(a != b for a, b in zip(initial['draws'][1:], values)) > 1:
                expected.append([size]+values)
    if accepted != expected:
        raise ValueError('wrong individual reduction')


def cycle(seed, hi, size, end, divisor, budget):
    base = dict(kind='counted', lo=0, hi=hi, sized=False, fail_at=size, fail_through=end)
    filtered = dict(base, multiple_of=divisor, fail_at=size-divisor+1)
    for group, p in [('plain', base), ('filtered', filtered), ('shared', dict(filtered, sized=True))]:
        run = oracle.record(p, seed, budget)
        validate(p, budget, run, size)
        yield group, ref.encode(dict(program=p, seed=seed, budget=budget)), ref.encode(
            dict(trace=run['trace'], result=run['result']))


def examples(seed):
    cases = []
    for i, row in enumerate(programs(seed)):
        for case in cycle(*row):
            if i < 8:
                first = case[2]['trace'][0]
                n, *readings = first['draws']
                if (n != i+3 or first['verdict'] != 'fail'
                        or not any(x and readings.count(x) >= 2 for x in readings)):
                    raise ValueError('opening failure needs repeated nonzero readings')
            cases.append(case)
    return cases


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--worker', nargs=2, action='append', metavar=('ID','COMMAND'), required=True)
    ap.add_argument('--out', type=Path, required=True)
    ap.add_argument('--seed', type=int, default=8423281)
    args = ap.parse_args()
    data = dict(hegeltest=h.__version__, libhegel=h._native.version(), seed=args.seed,
                revision=subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip(),
                workers={})
    cases = examples(args.seed)
    data['sha256'] = hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()
    return run_matrix(args, data, cases)


if __name__ == '__main__':
    raise SystemExit(main())
