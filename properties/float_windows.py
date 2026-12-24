"""Reduce scalar float shrink divergences by trace category."""
import argparse
import json
from pathlib import Path
import shlex
import subprocess

from differential import Campaign, exercise
import reference as ref


def draw(tc):
    g = ref.g
    width = tc.draw(g.sampled_from([32,64]))
    scale = 2.**tc.draw(g.integers(-8,8))
    a = tc.draw(g.integers(-32,32))
    b = tc.draw(g.integers(a+1,64))
    first = tc.draw(g.integers(a,b))
    last = tc.draw(g.integers(first,b))
    return dict(program=dict(kind='float',width=width,lo=a*scale,hi=b*scale,
                             fail_at=first*scale, fail_through=last*scale),
                seed=tc.draw(g.integers(0,2**63-1)),
                budget=tc.draw(g.sampled_from([1,2,3,8,9,10,11,32,64])))


def campaign(command, seed, count):
    with subprocess.Popen(shlex.split(command), stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, text=True) as worker:
        batch = exercise(Campaign(worker), 'float-windows', seed, count, make_case=draw)
        worker.stdin.close()
        if worker.wait():
            raise RuntimeError(command)
    return dict(seed=seed, hegeltest=ref.h.__version__, libhegel=ref.h._native.version(), **batch)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--seed', type=int, default=1586501)
    parser.add_argument('--cases', type=int, default=128)
    parser.add_argument('--worker', required=True)
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    report = campaign(args.worker,args.seed,args.cases)
    args.out.write_text(json.dumps(report,indent=2)+'\n')
    print(report['failures'], 'differences in', report['cases'], 'cases')
    raise SystemExit(bool(report['failures']))
