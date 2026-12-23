"""One closed-interval replay law over seven generated program shapes."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import shlex
import subprocess

from conformance import request
from counted_replay import oracle_check
from differential import draw, h, oracle, ref, SALT_ORDER
from recheck import replay_difference

FAMILIES = ('window', 'mapped-window', 'counted-filter-window', 'fixed-pair-window',
            'sum-window', 'clone-pair-window', 'clone-sibling-window')


def score(program, draws):
    kind = program['kind']
    if kind == 'streams':
        return sum(draws)
    if kind == 'list':
        return sum(draws[0])
    if kind in ('integer', 'affine', 'counted'):
        return draws[0]
    raise ValueError(kind)


def intervals(x):
    # Independently specify expected membership, including both equalities.
    yield 'singleton', x, x, True
    yield 'lower', x, x+1, True
    yield 'upper', x-1, x, True
    yield 'below', x+1, x+2, False
    yield 'above', x-2, x-1, False


def probes(case):
    p, seed = case['program'], case['seed']
    run = oracle.record(p, seed, case['budget'])
    result = run['result']
    if result['status'] != 'fail':
        return
    draws, blob = result['draws'], result['blob']
    x = score(p, draws)
    if not p['fail_at'] <= x <= p['fail_through']:
        raise ValueError(('invalid seed failure', case, draws))
    for label, lo, hi, fails in intervals(x):
        edited = dict(p, fail_at=lo, fail_through=hi)
        oracle_check(edited, seed, blob, draws if fails else None)
        event = dict(run['trace'][-1], verdict='fail' if fails else 'pass')
        expected = ref.encode(dict(trace=[event], result=result))
        yield label, dict(op='replay', program=ref.encode(edited), blob=blob), expected


def generate(family, seed, count):
    salt = (seed + SALT_ORDER.index(family)*0x9e3779b97f4a7c15) % 2**64
    cases = []
    h.run(lambda tc: cases.append(draw(tc, family, salt, True)), seed=salt, test_cases=count,
          database=None, print_blob=False, phases=[h.Phase.generate],
          suppress_health_check=[h.HealthCheck.too_slow])
    return cases


def check(command, examples):
    rows = {}
    with subprocess.Popen(shlex.split(command), text=True, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE) as worker:
        for family, index, label, req, expected in examples:
            row = rows.setdefault(family, {}).setdefault(label, dict(matched=0, differences=0))
            diff = replay_difference(expected, request(worker, req), exact_blob=True)
            if diff:
                row['differences'] += 1
                row.setdefault('first', dict(index=index, difference=diff))
            else:
                row['matched'] += 1
        worker.stdin.close()
        if worker.wait():
            raise RuntimeError(command)
    return rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--family', choices=FAMILIES, action='append')
    parser.add_argument('--seed', type=int, default=1462929)
    parser.add_argument('--cases', type=int, default=24)
    parser.add_argument('--worker', nargs=2, action='append', required=True)
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    if len(dict(args.worker)) != len(args.worker):
        parser.error('Duplicate worker')
    examples, inputs = [], {}
    for family in dict.fromkeys(args.family or FAMILIES):
        inputs[family] = []
        for i, case in enumerate(generate(family, args.seed, args.cases)):
            variants = list(probes(case))
            inputs[family].append(dict(case=case, exercised=bool(variants)))
            examples.extend((family, i, *v) for v in variants)
        if not any(item['exercised'] for item in inputs[family]):
            parser.error(f'No failure for {family}')
    workers = {}
    with ThreadPoolExecutor(max_workers=3) as pool:
        tasks = {name: pool.submit(check, command, examples) for name, command in args.worker}
        for name, task in tasks.items():
            rows = workers[name] = task.result()
            print(name, sum(r['matched'] for group in rows.values() for r in group.values()),
                  '/', len(examples), flush=True)
    report = dict(seed=args.seed, cases=args.cases, inputs=inputs, workers=workers,
                  revision=subprocess.check_output(['git', 'rev-parse', 'HEAD'], text=True).strip(),
                  hegeltest=h.__version__, libhegel=h._native.version())
    args.out.write_text(json.dumps(report, indent=2, sort_keys=True, allow_nan=False)+'\n')


if __name__ == '__main__':
    main()
