"""Require a complete flag run before crediting refusal of an edited recording."""
import argparse
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from pathlib import Path
import shlex
import subprocess

from conformance import request
from flag_runs import campaign
from forced_product import canonical, ref
from recheck import replay_difference


def edits(row, q):
    prefix = list(range(row['size']))
    bit, x = row['flag'], row['x']
    for name, tail in [('missing-bit', []), ('missing-int', [bit]),
                       ('integer-as-bit', [0, x]), ('bit-as-int', [bit, True])]:
        blob = canonical(prefix+tail)
        try:
            ref.record(q['program'], 0, blob, fail_always=True)
        except ref.h.DidNotReproduce:
            yield name, dict(q, blob=blob)
        else:
            raise ValueError(('unexpected replay', row, name))


def examples(seed):
    rows, histories, digest = campaign(seed)
    cases = []
    for row, history in zip(rows, histories, strict=True):
        _, q, expected = history[0]
        cases.append((q, expected, list(edits(row, q))))
    return rows, digest, cases


def measure(command, cases, subset=None):
    results = {}
    with subprocess.Popen(shlex.split(command), text=True, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE) as worker:
        for i, (q, expected, mutations) in enumerate(cases):
            diff = replay_difference(expected, request(worker, q), exact_blob=True)
            for name, edited in mutations:
                if subset and name != subset:
                    continue
                result = results.setdefault(name, dict(counts=Counter()))
                answer = request(worker, edited)
                if diff:
                    category = 'control'
                elif answer.get('error') and 'event' not in answer:
                    category = 'refused'
                else:
                    category = 'accepted'
                result['counts'][category] += 1
                if category != 'refused':
                    result.setdefault('first', dict(index=i, control=diff, answer=answer))
        worker.stdin.close()
        if worker.wait():
            raise RuntimeError(command)
    if not results:
        raise ValueError('unknown subset')
    return results


def digest_cases(cases):
    return hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--seed', type=int, default=1498001)
    parser.add_argument('--subset')
    parser.add_argument('--worker', nargs=2, action='append', required=True)
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    if len(dict(args.worker)) != len(args.worker):
        parser.error('duplicate worker')
    rows, parent, cases = examples(args.seed)
    with ThreadPoolExecutor(max_workers=3) as pool:
        jobs = {key: pool.submit(measure, cmd, cases, args.subset) for key, cmd in args.worker}
        workers = {key: job.result() for key, job in jobs.items()}
    report = dict(seed=args.seed, examples=rows, parent_sha256=parent, sha256=digest_cases(cases),
                  workers=workers, hegeltest=ref.h.__version__, libhegel=ref.h._native.version(),
                  revision=subprocess.check_output(['git', 'rev-parse', 'HEAD'], text=True).strip())
    if args.subset:
        report['subset'] = args.subset
    args.out.write_text(json.dumps(report, indent=2)+'\n')
