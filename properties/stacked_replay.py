"""Replay independently scheduled failures through the Python public API."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys

from conformance import difference
from filtered_history import campaign

DRIVER = Path(__file__).resolve().parents[1] / 'baselines/python_replay.py'
ZERO = 'AAEAAAAACgEAAAAA'


def probes(seed):
    # One draw, one callback, one exception. No generation or retry needed.
    yield 'F278', dict(lo=0, hi=0, seed=0, budget=1, scale=1, offset=0,
                       blobs=[ZERO], schedule=[[0, ['key']]], print_blob=True)
    rows, cases, _ = campaign(seed)
    for row, history in zip(rows, cases):
        _, req, base = history[0]
        x = base['result']['draws'][0] - req['program']['offset']
        assert x != 0
        saved = base['result']['blob']
        k = row['scale'] * (1 if x < 0 else -1)
        shift = req['program']['offset']
        y = k*x + shift
        for name, first, second, reverse, enabled in [
            ('last', ['reject', 'pass', 'reject', 'key'], ['value'], False, True),
            ('reverse', ['key'], ['pass', 'value'], True, True),
            ('survivor', ['pass', 'reject'] * 2, ['reject', 'value'], False, True),
            ('fixed', ['reject'] * 4, ['pass'] * 4, True, True),
            ('silent', ['key'], ['value'], False, False),
        ]:
            yield name, dict(lo=req['program']['lo'], hi=req['program']['hi'],
                             seed=row['seed'], budget=row['budget'], scale=k, offset=shift,
                             blobs=[ZERO, saved] if reverse else [saved, ZERO],
                             schedule=[[y, first], [shift, second]], print_blob=enabled)


def expected(p):
    calls, errors = [], []
    for y, steps in (reversed(p['schedule']) if p['blobs'][0] == ZERO else p['schedule']):
        calls.extend([y, step] for step in steps)
        if steps[-1] in ('key', 'value'):
            errors.append([steps[-1].title()+'Error', [y], [f'reading_1 = {y}']])
        elif len(steps) != 4:
            raise ValueError('incomplete retry schedule')
    return dict(calls=calls, status=['fixed', 'single', 'group'][len(errors)], errors=errors, hints=[])


def run(seed, subset=None):
    rows = [(name, p) for name, p in probes(seed) if subset in (None, name)]
    if not rows:
        raise ValueError('unknown subset')
    return compare_rows('python-stacked-replay', seed, rows, expected)


def compare_rows(law, seed, rows, predict):
    data = ''.join(json.dumps(p)+'\n' for _, p in rows)

    if len(set(data.splitlines())) != len(rows):
        raise ValueError('duplicate request')

    def measure(flag):
        out = subprocess.check_output([sys.executable, flag, DRIVER], input=data, text=True)
        return [json.loads(line) for line in out.splitlines()]

    original, native = measure('-I'), measure('-S')
    groups = {}
    for i, ((name, p), oracle, actual) in enumerate(zip(rows, original, native, strict=True)):
        if difference(oracle, predict(p)):
            raise ValueError(('unexpected original', p, oracle, predict(p)))
        group = groups.setdefault(name, dict(exact=0, total=0))
        group['total'] += 1
        if not difference(oracle, actual):
            group['exact'] += 1
        else:
            group.setdefault('first', dict(index=i, program=p, original=oracle, native=actual))
    digest = hashlib.sha256(json.dumps([rows, original, native], sort_keys=True).encode()).hexdigest()
    return dict(law=law, seed=seed, hegeltest='0.6.1', libhegel='0.53.8',
                sha256=digest, subsets=groups)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--seed', type=int, default=1473801)
    parser.add_argument('--subset')
    args = parser.parse_args()
    print(json.dumps(run(args.seed, args.subset), indent=2))
