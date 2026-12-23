"""Check the callback and compressed recording separately on a long signed list."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import shlex
import subprocess

from conformance import request
from mixed_campaign import payload
from pair_replay import body
from recheck import replay_difference
import reference as ref


def witness():
    p = dict(kind='list', lo=-32768, hi=32767, minimum=64, maximum=64, fail_at=-2097152)
    run = ref.record(p, 713414, budget=1, phases=(ref.h.Phase.generate,))
    xs, = run['result']['draws']
    if len(xs) != 64 or body(xs) != payload(run['result']['blob']):
        raise ValueError('unexpected signed list payload')
    return run


def check(cmd, run):
    with subprocess.Popen(shlex.split(cmd), text=True, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE) as worker:
        response = request(worker, dict(op='replay', program=run['program'], blob=run['result']['blob']))
        worker.stdin.close()
        if worker.wait():
            raise RuntimeError(cmd)
    return replay_difference(ref.encode(run), response, exact_blob=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--worker', nargs=2, action='append', required=True)
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    run = witness()
    report = dict(hegeltest=ref.h.__version__, libhegel=ref.h._native.version(),
                  revision=subprocess.check_output(['git','rev-parse','HEAD'], text=True).strip(),
                  program=run['program'], seed=run['seed'], budget=1, result=run['result'], workers={})
    with ThreadPoolExecutor(max_workers=4) as pool:
        jobs = {k: pool.submit(check, cmd, run) for k, cmd in args.worker}
        for key, job in jobs.items():
            diff = job.result()
            report['workers'][key] = diff or dict(category='exact')
            print(key, report['workers'][key]['category'], flush=True)
    args.out.write_text(json.dumps(report, indent=2)+'\n')
