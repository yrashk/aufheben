"""Shrink the allowed maximum while the recorded count stays zero."""
import argparse
import json
from pathlib import Path
import shlex
import subprocess

from conformance import request
from counted_replay import expected, oracle_check
from differential import exercise, g, h
from list_prefix import canonical
from recheck import replay_difference


def draw(tc):
    maximum = tc.draw(g.integers(0, 327680))
    return dict(op='replay', program=dict(kind='counted', lo=0, hi=maximum,
                                         sized=True, fail_at=0), blob=canonical((0,)))


class Probe:
    def __init__(self, worker):
        self.worker = worker

    def check(self, case):
        p, blob = case['program'], case['blob']
        oracle_check(p, 0, blob, [0])
        target = dict(trace=[expected(p, [0])], result=dict(blob=blob))
        return replay_difference(target, request(self.worker, case), exact_blob=True)


def measure(command, seed):
    with subprocess.Popen(shlex.split(command), stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, text=True) as worker:
        report = exercise(Probe(worker), 'count-bound', seed, 16, make_case=draw)
        worker.stdin.close()
        if worker.wait():
            raise RuntimeError(command)
    return report


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--worker', nargs=2, action='append', required=True)
    parser.add_argument('--out', type=Path, required=True)
    parser.add_argument('--seed', type=int, default=8423205)
    args = parser.parse_args()
    if len(dict(args.worker)) != len(args.worker):
        parser.error('duplicate worker')
    results = {k: measure(cmd, args.seed) for k, cmd in args.worker}
    report = dict(seed=args.seed, hegeltest=h.__version__, libhegel=h._native.version(),
                  revision=subprocess.check_output(['git', 'rev-parse', 'HEAD'], text=True).strip(),
                  workers=results)
    args.out.write_text(json.dumps(report, indent=2) + '\n')
