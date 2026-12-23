"""Compare forced list continuations with an ordinary stop on the same tape."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import shlex
import subprocess

from conformance import request
from recheck import h, ref


def probes():
    program = dict(kind='list', lo=0, hi=1, minimum=1, maximum=2, fail_at=1)
    for label, blob in [('continue', 'AAMAAAABAQAKAQAAAAEBAA=='),
                        ('stop', 'AAMAAAABAAAKAQAAAAEBAA==')]:
        run = ref.record(program, 1, blob)
        if run['result']['status'] != 'fail' or run['result']['draws'] != [[1]]:
            raise ValueError((label, run))
        yield label, dict(op='replay', program=program, blob=blob)


def check(command, inputs):
    with subprocess.Popen(shlex.split(command), text=True, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE) as worker:
        rows = {}
        for label, case in inputs.items():
            answer = request(worker, case)
            rows[label] = answer
        worker.stdin.close()
    if worker.returncode:
        raise RuntimeError(command)
    return rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--worker', nargs=2, action='append', required=True)
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    inputs = dict(probes())
    report = dict(inputs=inputs, hegeltest=h.__version__, libhegel=h._native.version(),
                  revision=subprocess.check_output(['git', 'rev-parse', 'HEAD'], text=True).strip())
    with ThreadPoolExecutor(max_workers=3) as pool:
        tasks = {key: pool.submit(check, cmd, inputs) for key, cmd in args.worker}
        report['workers'] = {key: task.result() for key, task in tasks.items()}
    args.out.write_text(json.dumps(report, indent=2, sort_keys=True) + '\n')


if __name__ == '__main__':
    main()
