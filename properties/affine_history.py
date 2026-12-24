"""Change units, reverse the failure interval, and replay the raw minimum."""
import argparse
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from pathlib import Path
import shlex
import subprocess

from conformance import compare, difference, request
from counted_replay import oracle_check
from recheck import replay_difference
import reference as ref


def examples(seed):
    rows = [(42, -100, 100, 10, 100, 3, -2, 7)]
    def draw(tc):
        inner = tc.draw(ref.g.integers(0, 2**32-1))
        lo = -tc.draw(ref.g.integers(8, 2048))
        hi = tc.draw(ref.g.integers(8, 2048))
        scale = tc.draw(ref.g.sampled_from([-7, 2, -1, 3]))
        offset = tc.draw(ref.g.integers(-50, 50))
        target = tc.draw(ref.g.integers(3, 12))
        probe = ref.record(dict(kind='integer', lo=lo, hi=hi), inner, budget=target)
        values = [event['draws'][0] for event in probe['trace']]
        x = values[-1]
        # Make the last draw the first failure. Leave at least one simpler
        # failing choice, without admitting a previous draw or zero.
        step = 1 if x > 0 else -1
        gap = min([abs(x)] + [abs(x-y) for y in values[:-1] if (x-y)*step >= 0])
        tc.assume(gap >= 2)
        width = tc.draw(ref.g.integers(1, gap-1))
        a, b = sorted((x, x-step*width))
        rows.append((inner, lo, hi, a, b, target, scale, offset))

    ref.h.run(draw, seed=seed, test_cases=16, database=None, phases=[ref.h.Phase.generate])
    if len(rows) != 17:
        raise ValueError('incomplete affine examples')
    return rows


def probes(seed, lo, hi, a, b, budget, scale, offset):
    p = dict(kind='integer', lo=lo, hi=hi, fail_at=a, fail_through=b)
    first, last = sorted((a*scale+offset, b*scale+offset))
    q = dict(p, kind='affine', scale=scale, offset=offset, fail_at=first, fail_through=last)
    runs = []
    for name, program, n in [('raw', p, budget), ('short', q, budget-1), ('mapped', q, budget)]:
        run = ref.record(program, seed, budget=n)
        runs.append(run)
        yield name, dict(program=program, seed=seed, budget=n), run
    raw, short, mapped = runs
    for run in (raw, mapped):
        if run['result']['status'] != 'fail' or not any(e.get('accepted') for e in run['trace']):
            raise ValueError(('expected an accepted shrink', run['program']))
    if short['result'] != {'status':'pass'} or short['trace'] != mapped['trace'][:budget-1]:
        raise ValueError('shorter budget must stop just before the failure')
    projected = [dict(e, draws=[e['draws'][0]*scale+offset]) for e in raw['trace']]
    if difference(projected, mapped['trace']) or raw['result']['blob'] != mapped['result']['blob']:
        raise ValueError(('changing units changed the underlying history', p, q))
    minimum = a if a > 0 else b
    if raw['result']['draws'] != [minimum]:
        raise ValueError(('wrong endpoint', raw['result'], minimum))
    blob = raw['result']['blob']
    fixed = dict(q, fail_at=last+1, fail_through=last+1)
    oracle_check(q, seed, blob, mapped['result']['draws'])
    oracle_check(fixed, seed, blob, None)
    for name, program, verdict in [('replay', q, 'fail'), ('repair', fixed, 'pass')]:
        event = dict(mapped['trace'][-1], verdict=verdict)
        yield name, dict(op='replay', program=program, blob=blob), dict(trace=[event], result=dict(blob=blob))


def campaign(seed):
    rows = examples(seed)
    cases = [list(probes(*row)) for row in rows]
    digest = hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()
    return rows, cases, digest


def check_step(worker, req, expected):
    """A stale tape counts only if the same worker handles its valid control."""
    if 'control' in expected:
        valid, result = expected['control']
        diff = replay_difference(result, request(worker,valid), exact_blob=True)
        answer = request(worker,req)
        if diff:
            return dict(category='control:'+diff['category'], difference=diff)
        if not isinstance(answer.get('error'),str) or not answer['error'] or 'event' in answer:
            return dict(category='accepted-invalid' if expected.get('invalid_argument') else 'accepted-stale',
                        response=answer)
        if expected.get('retry'):
            diff = replay_difference(result, request(worker,valid), exact_blob=True)
            if diff:
                return dict(category='retry:'+diff['category'], difference=diff)
        return None
    answer = request(worker,req)
    return (replay_difference(expected,answer,exact_blob=True) if 'op' in req
            else compare(expected,answer))


def measure(command, cases):
    groups = {}
    with subprocess.Popen(shlex.split(command), text=True, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE) as worker:
        for i, checks in enumerate(cases):
            for name, req, expected in checks:
                diff = check_step(worker,req,expected)
                row = groups.setdefault(name, dict(counts=Counter()))
                row['counts'][diff['category'] if diff else 'exact'] += 1
                if diff:
                    row.setdefault('first', dict(index=i, difference=diff))
        worker.stdin.close()
        if worker.wait():
            raise RuntimeError(command)
    return groups


def run_campaign(campaign, seed, description, *, export_inputs=None):
    parser = argparse.ArgumentParser(description=description)
    parser.add_argument('--worker', nargs=2, action='append', required=True)
    parser.add_argument('--seed', type=int, default=seed)
    parser.add_argument('--out', type=Path, required=True)
    parser.add_argument('--subset', help='measure one named step of each history')
    args = parser.parse_args()
    if len(dict(args.worker)) != len(args.worker):
        parser.error('duplicate worker')
    rows, cases, digest = campaign(args.seed)
    report = dict(seed=args.seed, examples=rows, sha256=digest, hegeltest=ref.h.__version__,
                  libhegel=ref.h._native.version(), workers={},
                  revision=subprocess.check_output(['git','rev-parse','HEAD'], text=True).strip())
    if args.subset is not None:
        cases = [[step for step in history if step[0] == args.subset] for history in cases]
        if not all(len(history) == 1 for history in cases):
            parser.error('unknown or ambiguous subset')
        report['subset'] = args.subset
    if export_inputs:
        report['inputs'] = export_inputs(cases)
    with ThreadPoolExecutor(max_workers=3) as pool:
        jobs = {key: pool.submit(measure, cmd, cases) for key, cmd in args.worker}
        for key, job in jobs.items():
            groups = report['workers'][key] = job.result()
            print(key, sum(g['counts']['exact'] for g in groups.values()), flush=True)
    args.out.write_text(json.dumps(report, indent=2)+'\n')


if __name__ == '__main__':
    run_campaign(campaign, 8423181, __doc__)
