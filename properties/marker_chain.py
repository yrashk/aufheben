"""Read a worker's own saved prefix after changing length, encoding and verdict."""
import argparse
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from pathlib import Path
import shlex
import subprocess

from conformance import request
from counted_replay import oracle_check
from list_prefix import blob_kind
from marker_distances import examples
from recheck import replay_difference
import reference as ref
from variable_markers import FALSE, expected, records, tape
from wide_replay import envelope


def chain(prefix, motif, packed):
    xs = prefix + motif
    parts = records(xs)
    parts[0] = FALSE  # The first slot is mandatory. Saving it must restore true.
    start = envelope(tape(parts), packed)
    current = start
    steps = []
    for name, low, high, taken, passing in [
        ('restore', 1, len(xs), xs, False),
        ('cut', 0, len(prefix), prefix, False),
        ('reopen', 0, len(xs), prefix, True),
        ('one', 0, 1, xs[:1], False),
        ('reopen-one', 0, 3, xs[:1], True),
        ('missing', 2, 3, None, False),
        ('restart', 1, len(xs), xs, False),
    ]:
        source = start if name in ('restore', 'restart') else current
        p = dict(kind='list', minimum=low, maximum=high, lo=-(1<<30), hi=(1<<30)-1,
                 fail_at=sum(taken or [])+int(passing))
        oracle_check(p, 0, source, None if passing or taken is None else [taken])
        result = expected(p, taken, passing) if taken is not None else None
        if result:
            current = result['result']['blob']
            if blob_kind(result['result']) != ('raw' if len(taken) == 1 else 'zlib'):
                raise ValueError('recording did not cross the encoding boundary')
        steps.append((name, dict(op='replay', program=p, blob=source), result))
    return steps


def campaign(seed):
    rows = [(f'{i//4}-{distance}', chain(prefix, motif, i % 2 == 0))
            for i, (distance, prefix, motif) in enumerate(examples(seed))]
    return rows, hashlib.sha256(json.dumps(rows, sort_keys=True).encode()).hexdigest()


def compare(rows, send):
    counts, first = {}, {}
    for case, steps in rows:
        saved = None
        for name, req, target in steps:
            group = counts.setdefault(name, Counter())
            if name in ('restore', 'restart'):
                saved = req['blob']
            if saved is None:
                group['untested'] += 1
                continue
            actual = send(dict(req, blob=saved))
            if target is None:
                rejected = isinstance(actual.get('error'), str) and bool(actual['error'])
                category = 'exact' if rejected else 'accepted-missing'
                saved = None
            else:
                diff = replay_difference(target, actual, exact_blob=True)
                category = diff['category'] if diff else 'exact'
                # An alternate envelope is still a valid input for the next step.
                saved = actual.get('blob') if category in ('exact', 'replay:envelope') else None
            group[category] += 1
            if category != 'exact':
                first.setdefault(category, [case, name])
    return dict(counts=counts, first=first)


def measure(command, rows):
    with subprocess.Popen(shlex.split(command), text=True, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE) as worker:
        result = compare(rows, lambda req: request(worker, req))
        worker.stdin.close()
        if worker.wait():
            raise RuntimeError(command)
    return result


def run_campaign(campaign, seed, description):
    parser = argparse.ArgumentParser(description=description)
    parser.add_argument('--worker', nargs=2, action='append', required=True)
    parser.add_argument('--out', type=Path, required=True)
    parser.add_argument('--seed', type=int, default=seed)
    args = parser.parse_args()
    if len(dict(args.worker)) != len(args.worker):
        parser.error('duplicate worker')
    rows, digest = campaign(args.seed)
    report = dict(seed=args.seed, hegeltest=ref.h.__version__, libhegel=ref.h._native.version(),
                  revision=subprocess.check_output(['git','rev-parse','HEAD'], text=True).strip(),
                  sha256=digest, workers={})
    with ThreadPoolExecutor(max_workers=3) as pool:
        jobs = {key: pool.submit(measure, cmd, rows) for key, cmd in args.worker}
        for key, job in jobs.items():
            result = report['workers'][key] = job.result()
            print(key, sum(g['exact'] for g in result['counts'].values()), result['first'], flush=True)
    args.out.write_text(json.dumps(report, indent=2)+'\n')


if __name__ == '__main__':
    run_campaign(campaign, 8423171, __doc__)
