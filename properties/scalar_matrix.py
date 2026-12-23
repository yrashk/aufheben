"""Measure scalar tape variants and changed predicates separately from generation."""
import argparse
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from pathlib import Path
import shlex
import subprocess

from conformance import request
from counted_replay import oracle_check
from recheck import replay_difference
from scalar_replay import probes, programs, ref


def examples(seed, count):
    for program, case_seed in programs(seed, count):
        for variant, req, expected in probes(program, case_seed):
            if expected is None:
                yield dict(variant=variant, mode='invalid', request=req, event=None, blob=None)
                continue
            event, blob = expected['trace'][-1], expected['result']['blob']
            yield dict(variant=variant, mode='failure', request=req, event=event, blob=blob)
            # A scalar affine draw fits in i64 for this generator. Shift the
            # failing interval off the actual output, retaining the raw choice.
            target = event['draws'][0] + 1
            fixed = dict(program, fail_at=target, fail_through=target)
            oracle_check(fixed, case_seed, req['blob'], None)
            yield dict(variant=variant, mode='repaired', request=dict(req, program=ref.encode(fixed)),
                       event=dict(event, verdict='pass'), blob=blob)


def compare(case, response):
    if case['mode'] == 'invalid':
        if isinstance(response.get('error'), str) and response['error']:
            return None
        return dict(category='accepted-invalid', response=response)
    expected = dict(trace=[case['event']], result=dict(blob=case['blob']))
    return replay_difference(expected, response)


def measure(worker, samples):
    key, command = worker
    matched, differences = Counter(), {}
    with subprocess.Popen(shlex.split(command), text=True, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE) as proc:
        for index, case in enumerate(samples):
            diff = compare(case, request(proc, case['request']))
            if diff:
                name = case['mode'] + '/' + case['variant']
                row = differences.setdefault(name, dict(index=index, difference=diff, count=0))
                row['count'] += 1
            else:
                matched[case['mode']] += 1
        proc.stdin.close()
        if proc.wait():
            raise RuntimeError(command)
    print(key, sum(matched.values()), '/', len(samples), flush=True)
    return key, dict(matched=matched, differences=differences)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--seed', type=int, default=1452225)
    parser.add_argument('--cases', type=int, default=16)
    parser.add_argument('--worker', nargs=2, action='append', required=True, metavar=('ID','COMMAND'))
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    if len(dict(args.worker)) != len(args.worker) or args.cases < 1:
        parser.error('use distinct workers and a positive sample size')
    revision = subprocess.check_output(['git','rev-parse','HEAD'], text=True).strip()
    ref.corpus(seeds=())
    samples = list(examples(args.seed, args.cases))
    digest = hashlib.sha256(json.dumps(samples, sort_keys=True, allow_nan=False).encode()).hexdigest()
    with ThreadPoolExecutor(max_workers=3) as pool:
        workers = dict(pool.map(lambda w: measure(w, samples), args.worker))
    indices = sorted({row['index'] for w in workers.values() for row in w['differences'].values()})
    report = dict(seed=args.seed, cases=args.cases, revision=revision,
                  hegeltest=ref.h.__version__, libhegel=ref.h._native.version(),
                  sha256=digest, counts=Counter(case['mode'] for case in samples),
                  witnesses={str(i): samples[i] for i in indices}, workers=workers)
    args.out.write_text(json.dumps(report, indent=2, sort_keys=True, allow_nan=False)+'\n')


if __name__ == '__main__':
    main()
