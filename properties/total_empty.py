"""Shrink packets when the empty packet also fails, changing only the verdict rule."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess

from count_empty import programs, validate
from matrix import h, oracle, ref, run_matrix


def cycle(seed, hi, sized, divisor, budget):
    base = dict(kind='counted-sum', lo=0, hi=hi, sized=sized, fail_at=0, shrink=True)
    histories = []
    for label, program, count in [
        ('empty', base, budget),
        ('exact', dict(base, fail_through=0), budget),
        ('filtered', dict(base, fail_through=0, multiple_of=divisor), budget),
        ('random', dict(base, hi=min(10, hi)), 1),
    ]:
        run = oracle.record(program, seed, count)
        validate(program, count, run)
        if run['result']['status'] != 'fail':
            raise ValueError('expected an initial failure')
        histories.append(run['trace'])
        yield label, ref.encode(dict(program=program, seed=seed, budget=count)), ref.encode(
            dict(trace=run['trace'], result=run['result']))

    def probes(trace):
        return [{k: v for k, v in event.items() if k != 'verdict'} for event in trace]

    empty, exact, filtered, random = histories
    if not probes(empty) == probes(exact) == probes(filtered):
        raise ValueError('verdict changed the empty minimum probe schedule')
    # A random first packet must reach zero via the coarse shape probe.
    if random[0]['draws'][0] and (random[6]['draws'] != [0] or random[6]['accepted']):
        raise ValueError('wrong coarse zero probe')


def examples(seed):
    return [case for row in programs(seed) for case in cycle(*row)]


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--worker', nargs=2, action='append', metavar=('ID','COMMAND'), required=True)
    ap.add_argument('--out', type=Path, required=True)
    ap.add_argument('--seed', type=int, default=8423311)
    args = ap.parse_args()
    data = dict(hegeltest=h.__version__, libhegel=h._native.version(), seed=args.seed,
                revision=subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip(),
                workers={})
    cases = examples(args.seed)
    data['sha256'] = hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()
    return run_matrix(args, data, cases)


if __name__ == '__main__':
    raise SystemExit(main())
