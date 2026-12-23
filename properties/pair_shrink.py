"""Compare complete shrink histories for two integer fields and their projections."""
import argparse
from collections import Counter
from contextlib import ExitStack
import hashlib
import json
from pathlib import Path
import subprocess
import sys

from conformance import difference, request
from mapped_replay import pair
import oracle
from reference import g, h

ROOT = Path(__file__).resolve().parents[1]
REPORTS = ROOT / 'properties/reports'


def generate(seed, count):
    cases = []

    def draw(tc):
        n = tc.draw(g.sampled_from([3, 5, 10, 17, 32, 127]))
        start = tc.draw(g.integers(1, min(4, n)))
        a = tc.draw(g.sampled_from([-5, -1, 1, 3]))
        b = tc.draw(g.integers(-5, 5))
        c = tc.draw(g.sampled_from([-2, 1, 3]))
        d = tc.draw(g.integers(-3, 3))
        shape = tc.draw(g.sampled_from(['flat', 'nested', 'plain']))
        s = tc.draw(g.integers(0, 2**32-1)) ^ seed
        domain = dict(lo=-n, hi=n)
        left = dict(kind='affine', **domain, scale=a, offset=b)
        right = dict(kind='affine', **domain, scale=c, offset=d)
        if shape == 'nested':
            right = dict(kind='tuple', parts=[right])
        elif shape == 'plain':
            right = dict(kind='integer', **domain)
            c, d = 1, 0
        threshold = pair(abs(a)*start+b, abs(c)+d, shape == 'nested')
        p = dict(kind='tuple', parts=[left, right], fail_at=threshold)
        cases.append(dict(program=p, seed=s, budget=tc.draw(g.sampled_from([12, 24, 32]))))

    h.run(draw, seed=seed, test_cases=count, database=None, print_blob=False, phases=[h.Phase.generate])
    return cases


def inputs():
    historical = json.loads((REPORTS / 'tuple-replay-after.json').read_text())['histories']
    saved = [{k: row[k] for k in ('program', 'seed', 'budget')} for row in historical]
    seen = set()
    for name, rows in [('historical', saved), ('extended', generate(1473301, 48)),
                       ('fresh', generate(1473517, 160))]:
        for case in rows:
            key = json.dumps(case, sort_keys=True)
            if key not in seen:
                seen.add(key)
                yield name, json.loads(key)


def expected(case):
    run = oracle.record(case['program'], case['seed'], case['budget'])
    result, trace = run['result'], run['trace']
    if result['status'] == 'fail':
        if trace[-1]['phase'] != 'final' or result['draws'] != [run['program']['fail_at']]:
            raise ValueError('failed to reach the lexicographic boundary')
        if not any(e['phase'] == 'shrink' for e in trace):
            raise ValueError('no shrink probes')
    elif result['status'] != 'pass' or len(trace) != case['budget']:
        raise ValueError('missing generation attempts')
    return json.loads(json.dumps(dict(trace=trace, result=result)))


def check(worker, case, run, native):
    got = request(worker, case)
    diff = difference(run, got)
    if diff:
        return got.get('error') or diff
    if native and run['result']['status'] == 'fail':
        final = run['trace'][-1]
        first, second = final['draws'][0]
        for verdict, threshold in [('fail', case['program']['fail_at']), ('pass', [first+1, second])]:
            p = dict(case['program'], fail_at=threshold)
            blob = got['result']['blob']
            replay = request(worker, dict(op='replay', program=p, blob=blob))
            diff = difference(dict(event=dict(final, verdict=verdict), blob=blob), replay)
            if diff:
                return diff


def campaign(root=ROOT, baseline=True, *, cases=None, replay_only=None, replay_check=None):
    paths = {'python': 'worker.py', 'python-frontend': 'frontend_worker.py'}
    commands = {k: [sys.executable, '-S', root/'implementations/python'/v] for k, v in paths.items()}
    if baseline:
        commands['original'] = [sys.executable, '-I', '-B', ROOT/'baselines/workers/python.py']
    replay_only = replay_only or {}
    commands.update(replay_only)
    records = []
    results = {k: {} for k in commands}
    with ExitStack() as stack:
        workers = {k: stack.enter_context(subprocess.Popen(cmd, stdin=subprocess.PIPE,
                    stdout=subprocess.PIPE, text=True)) for k, cmd in commands.items()}
        identity = json.loads(workers['original'].stdout.readline()) if baseline else None
        schedules = inputs() if cases is None else cases
        for group, case in schedules:
            run = expected(case)
            trace = run['trace']
            records.append(dict(group=group, case=case, status=run['result']['status'],
                                attempts=sum(e['phase'] == 'shrink' for e in trace),
                                accepted=sum(e.get('accepted', False) for e in trace),
                                interrupted=sum(e['verdict'] == 'interrupted' for e in trace),
                                digest=hashlib.sha256(json.dumps(trace, sort_keys=True).encode()).hexdigest()))
            for key, worker in workers.items():
                only = key in replay_only
                if only and run['result']['status'] != 'fail':
                    continue
                row = results[key].setdefault(group, dict(matched=0))
                diff = None if only else check(worker, case, run, key != 'original' and not replay_check)
                if not diff and replay_check and key != 'original' and run['result']['status'] == 'fail':
                    diff = replay_check(worker, case, run)
                if diff:
                    row.setdefault('first', dict(index=len(records)-1, difference=diff))
                else:
                    row['matched'] += 1
        for worker in workers.values():
            worker.stdin.close()
            if worker.wait():
                raise ValueError('worker failed')
    return dict(hegeltest=h.__version__, libhegel=h._native.version(), baseline=identity,
                cases=records, workers=results)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    data = campaign()
    data["revision"] = subprocess.check_output(["git", "-C", ROOT, "rev-parse", "HEAD"], text=True).strip()
    print(Counter(r['group'] for r in data['cases']), data['workers'])
    args.out.write_text(json.dumps(data, indent=2)+'\n')
