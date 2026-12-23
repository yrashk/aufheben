"""Reproducible shared sample of differential programs for the published matrix."""
import argparse
import concurrent.futures
import json
from pathlib import Path
import selectors
import shlex
import subprocess
import sys
from conformance import compare
from differential import FAMILIES, EXPERIMENTAL, SALT_ORDER, draw, h, oracle, ref


def examples(seed, count):
    for family in FAMILIES + EXPERIMENTAL:
        salt = (seed + SALT_ORDER.index(family) * 0x9e3779b97f4a7c15) % 2**64
        inputs = []
        h.run(lambda tc: inputs.append(draw(tc, family, salt, True)), seed=salt,
              test_cases=count, database=None, print_blob=False, phases=[h.Phase.generate],
              suppress_health_check=[h.HealthCheck.too_slow])
        for case in inputs:
            run = oracle.record(case['program'], case['seed'], case['budget'])
            yield family, ref.encode(case), ref.encode(dict(trace=run['trace'], result=run['result']))


def check(cmd, cases):
    results = {}
    with subprocess.Popen(shlex.split(cmd), text=True, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE) as worker, selectors.DefaultSelector() as ready:
        ready.register(worker.stdout, selectors.EVENT_READ)
        try:
            for i,(family,case,expected) in enumerate(cases):
                row = results.setdefault(family, dict(matched=0, errors=0, differences=0))
                print(json.dumps(case, allow_nan=False), file=worker.stdin, flush=True)
                # The first request can include JIT compilation under load.
                if not ready.select(timeout=180 if i == 0 else 60):
                    raise TimeoutError(f'{cmd}: no response at {family} #{i}')
                line = worker.stdout.readline()
                if not line:
                    raise RuntimeError(f'{cmd}: stopped at {family} #{i}')
                actual = json.loads(line)
                if 'error' in actual:
                    row['errors'] += 1
                    row.setdefault('error', dict(index=i, message=str(actual['error'])[:240]))
                else:
                    diff = compare(expected, actual)
                    if diff:
                        row['differences'] += 1
                        row.setdefault('difference', dict(index=i, **diff))
                    else:
                        row['matched'] += 1
        finally:
            if sys.exc_info()[0]:
                worker.kill()
    if worker.returncode:
        raise RuntimeError(f'{cmd}: exit {worker.returncode}')
    return results


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--worker', nargs=2, action='append', metavar=('ID','COMMAND'), required=True)
    ap.add_argument('--out', type=Path, required=True)
    ap.add_argument('--seed', type=int, default=8019339572)
    ap.add_argument('--count', type=int, default=6)
    args = ap.parse_args()
    data = dict(hegeltest=h.__version__, libhegel=h._native.version(), seed=args.seed,
                count=args.count, revision=subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip(),
                workers={})
    cases = list(examples(args.seed, args.count))
    return run_matrix(args, data, cases)


def run_matrix(args, data, cases):
    """Run a common input list and checkpoint completed workers."""
    if len({name for name, _ in args.worker}) != len(args.worker):
        raise ValueError('duplicate worker name')
    data['inputs'] = [dict(family=family, **case) for family,case,_ in cases]
    print(len(cases),'programs', flush=True)
    failed = False
    with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
        tasks = {pool.submit(check,cmd,cases):key for key,cmd in args.worker}
        for task in concurrent.futures.as_completed(tasks):
            key = tasks[task]
            try:
                data['workers'][key] = task.result()
                print(key, sum(row['matched'] for row in task.result().values()), flush=True)
            except Exception as exc:
                failed = True
                print(key, exc, file=sys.stderr, flush=True)
            args.out.write_text(json.dumps(data, sort_keys=True, indent=1,allow_nan=False)+'\n')
    return int(failed)


if __name__ == '__main__':
    sys.exit(main())
