"""Keep the exact verdict positions of the two signed-window campaigns."""
import argparse
import hashlib
import json
from pathlib import Path
import shlex
import subprocess

from conformance import compare, request
from differential import oracle, ref


SOURCE = Path(__file__).parent / 'reports/shifted-generation-fixed.json'


def observe(command):
    results = {}
    with subprocess.Popen(shlex.split(command), text=True, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE) as worker:
        for batch in json.loads(SOURCE.read_text())['batches']:
            errors = {}
            for i, case in enumerate(batch['inputs']):
                run = oracle.record(case['program'], case['seed'], case['budget'])
                response = request(worker, ref.encode(case))
                diff = compare(ref.encode(run), response)
                if diff:
                    errors[str(i)] = diff
            results[batch['family']] = errors
        worker.stdin.close()
        if worker.wait():
            raise RuntimeError(command)
    return results


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--worker', required=True)
    parser.add_argument('--before', help='build the worker from b03319b8 for the historical comparison')
    args = parser.parse_args()
    current = observe(args.worker)
    if any(current.values()):
        raise ValueError(current)
    if args.before:
        print(json.dumps(dict(source=SOURCE.name, sha256=hashlib.sha256(SOURCE.read_bytes()).hexdigest(),
                              before=observe(args.before), current=current), indent=2))
