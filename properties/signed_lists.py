"""Replay signed list recordings after changing the predicate or appending choices."""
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
from list_prefix import canonical
from long_list_recording import witness
from pair_replay import body
from recheck import replay_difference
from wide_replay import envelope
import reference as ref


def examples(seed):
    run = witness()
    xs, = run['result']['draws']
    if canonical(tuple(xs)) != run['result']['blob']:
        raise ValueError('singleton writer and original generation disagree')
    # Deletion-reduced F258. Also check every one-element deletion as a control.
    small = xs[16:22] + xs[34:35] + xs[39:51] + xs[52:]
    rows = [('original', xs, 16), ('reduced', small, 16)]
    for i in range(len(small)):
        rows.append(('delete', small[:i]+small[i+1:], 16))

    def draw(tc):
        bits = tc.draw(ref.g.sampled_from([8, 9, 15, 16, 17, 24, 32]))
        n = tc.draw(ref.g.integers(16, 96))
        bound = 1 << (bits-1)
        values = tc.draw(ref.g.lists(ref.g.integers(-bound, bound-1), min_size=n, max_size=n))
        rows.append(('generated', values, bits))

    ref.h.run(draw, seed=seed, test_cases=24, database=None, phases=[ref.h.Phase.generate])
    return rows


def probes(xs, bits):
    n = len(xs)
    bound = 1 << (bits-1)
    recorded = canonical(tuple(xs))
    if len(body(xs)) > 1024:
        raise ValueError('outside single-block comparison')
    constraints = dict(min_value=-bound, max_value=bound-1, weights=None, shrink_towards=0)
    nodes = [dict(type='integer', value=x, was_forced=False, constraints=constraints) for x in xs]
    for name, blob, delta in [('saved', recorded, 0), ('raised', recorded, 1),
                              ('suffix', envelope(body(xs+[0])), 0)]:
        p = dict(kind='list', lo=-bound, hi=bound-1, minimum=n, maximum=n, fail_at=sum(xs)+delta)
        oracle_check(p, 0, blob, None if delta else [xs])
        event = dict(phase='final', verdict='pass' if delta else 'fail', draws=[xs], choice_nodes=nodes)
        yield name, dict(op='replay', program=p, blob=blob), dict(trace=[event], result=dict(blob=recorded))


def measure(cmd, cases):
    groups = {}
    with subprocess.Popen(shlex.split(cmd), text=True, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE) as worker:
        for i, (group, probes_) in enumerate(cases):
            for change, req, expected in probes_:
                row = groups.setdefault(group, {}).setdefault(change, dict(counts=Counter()))
                diff = replay_difference(expected, request(worker, req), exact_blob=True)
                category = diff['category'] if diff else 'exact'
                row['counts'][category] += 1
                if diff:
                    row.setdefault('first', {}).setdefault(category, i)
        worker.stdin.close()
        if worker.wait():
            raise RuntimeError(cmd)
    return groups


def campaign(seed, group=None, change=None):
    rows = [row for row in examples(seed) if group is None or row[0] == group]
    cases = [(g, [probe for probe in probes(xs, bits) if change is None or probe[0] == change])
             for g, xs, bits in rows]
    digest = hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()
    return rows, cases, digest


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--worker', nargs=2, action='append', required=True)
    parser.add_argument('--seed', type=int, default=8423121)
    parser.add_argument('--group', choices=['original', 'reduced', 'delete', 'generated'])
    parser.add_argument('--change', choices=['saved', 'raised', 'suffix'])
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    if len(dict(args.worker)) != len(args.worker):
        parser.error('duplicate worker')
    rows, cases, digest = campaign(args.seed, args.group, args.change)
    report = dict(hegeltest=ref.h.__version__, libhegel=ref.h._native.version(),
                  revision=subprocess.check_output(['git', 'rev-parse', 'HEAD'], text=True).strip(),
                  seed=args.seed, examples=rows, sha256=digest, workers={})
    with ThreadPoolExecutor(max_workers=4) as pool:
        jobs = {k: pool.submit(measure, cmd, cases) for k, cmd in args.worker}
        for key, job in jobs.items():
            groups = report['workers'][key] = job.result()
            print(key, sum((r['counts'] for g in groups.values() for r in g.values()), Counter()), flush=True)
    args.out.write_text(json.dumps(report, indent=2)+'\n')
