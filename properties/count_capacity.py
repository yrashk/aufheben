"""Keep the maximum fixed and test actual counts on either side of storage limits."""
import argparse
import json
from pathlib import Path
import shlex
import subprocess

from conformance import request
from counted_replay import expected, oracle_check
from list_prefix import canonical
from recheck import replay_difference
import reference as ref

COUNTS = (0, 127, 128, 129, 254, 255, 583, 584, 1023, 1024)


def example(n):
    draws = [n] + [1] * n
    p = dict(kind='counted', lo=0, hi=1024, sized=True, fail_at=n)
    blob = canonical(tuple(draws))
    oracle_check(p, 0, blob, draws)
    return (dict(op='replay', program=p, blob=blob),
            dict(trace=[expected(p, draws)], result=dict(blob=blob)))


def measure(command, cases):
    results = {}
    with subprocess.Popen(shlex.split(command), stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, text=True) as worker:
        for n, (req, target) in cases.items():
            diff = replay_difference(target, request(worker, req), exact_blob=True)
            results[n] = diff['category'] if diff else 'exact'
        worker.stdin.close()
        if worker.wait():
            raise RuntimeError(command)
    return results


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--worker', nargs=2, action='append', required=True)
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    if len(dict(args.worker)) != len(args.worker):
        parser.error('duplicate worker')
    cases = {n: example(n) for n in COUNTS}
    report = dict(hegeltest=ref.h.__version__, libhegel=ref.h._native.version(),
                  revision=subprocess.check_output(['git','rev-parse','HEAD'], text=True).strip(),
                  requests=[req for req, _ in cases.values()], workers={})
    for name, command in args.worker:
        result = report['workers'][name] = measure(command, cases)
        print(name, result, flush=True)
    args.out.write_text(json.dumps(report, indent=2)+'\n')
