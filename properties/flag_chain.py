"""Feed each worker its own returned recording when releasing a forced Boolean."""
import argparse
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import shlex
import subprocess

from conformance import request
from flag_release import campaign, ref
from recheck import replay_difference


def chain(command, histories, subset=None):
    results = {}
    with subprocess.Popen(shlex.split(command),text=True,stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE) as worker:
        for index,history in enumerate(histories):
            steps = {name:(q,r) for name,q,r in history}
            for parent in ('force','short'):
                if parent not in steps or subset not in (None,parent):
                    continue
                group = results.setdefault(parent,dict(counts=Counter()))
                q,expected = steps[parent]
                answer = request(worker,q)
                diff = replay_difference(expected,answer,exact_blob=True)
                stage = parent
                if not diff:
                    rewritten = answer['blob']
                    for stage in ('release','repair'):
                        q,expected = steps[stage]
                        if rewritten != q['blob']:
                            raise ValueError('oracle transition has different bytes')
                        answer = request(worker,dict(q,blob=rewritten))
                        diff = replay_difference(expected,answer,exact_blob=True)
                        if diff:
                            break
                group['counts'][stage+':'+diff['category'] if diff else 'exact'] += 1
                if diff:
                    group.setdefault('first',dict(index=index,stage=stage,difference=diff))
        worker.stdin.close()
        if worker.wait():
            raise RuntimeError(command)
    if not results:
        raise ValueError('unknown chain')
    return results


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--worker',nargs=2,action='append',required=True)
    parser.add_argument('--out',type=Path,required=True)
    parser.add_argument('--seed',type=int,default=1510101)
    parser.add_argument('--subset',choices=['force','short'])
    args = parser.parse_args()
    if len(dict(args.worker)) != len(args.worker):
        parser.error('duplicate worker')
    rows,histories,digest = campaign(args.seed)
    with ThreadPoolExecutor(max_workers=3) as pool:
        jobs = {key:pool.submit(chain,cmd,histories,args.subset) for key,cmd in args.worker}
        data = dict(seed=args.seed,examples=rows,parent_sha256=digest,
                    hegeltest=ref.h.__version__,libhegel=ref.h._native.version(),
                    revision=subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip(),
                    workers={key:job.result() for key,job in jobs.items()})
    if args.subset:
        data['subset'] = args.subset
    args.out.write_text(json.dumps(data,indent=2)+'\n')
