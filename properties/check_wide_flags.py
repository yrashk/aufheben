"""Verify exact replay or the published failure category at every individual input."""
import argparse
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import shlex
import subprocess

from conformance import request
from recheck import replay_difference
from wide_flag_runs import campaign


ROOT = Path(__file__).parent / 'reports'


def read(name):
    return json.loads((ROOT / f'{name}.json').read_text())


def observe(command, histories):
    failed = {}
    with subprocess.Popen(shlex.split(command), text=True, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE) as worker:
        for index, steps in enumerate(histories):
            for step, q, expected in steps:
                diff = replay_difference(expected, request(worker, q), exact_blob=True)
                if diff:
                    failed.setdefault(step, {})[str(index)] = diff['category']
        worker.stdin.close()
        if worker.wait():
            raise RuntimeError(command)
    return failed


def published(suffix, *, historical=False):
    batch = read('wide-flag-runs'+suffix)
    for key in (['lua'] if historical else ['lua', 'c', 'cobol']):
        update = read(key+'-wide-flag-runs'+suffix)
        if (any(batch[k] != update[k] for k in ('sha256', 'examples', 'seed', 'hegeltest', 'libhegel'))
                or set(update['workers']) != {key}):
            raise ValueError(f'different {key} inputs')
        batch['workers'].update(update['workers'])
    return batch


def validate(batch, path, failed):
    groups = batch['workers'][path]
    if not failed.keys() <= groups.keys():
        raise ValueError(f'unknown subset for {path}')
    indices = {str(i) for i in range(len(batch['examples']))}
    for name, group in groups.items():
        errors = failed.get(name, {})
        counts = Counter(errors.values())
        counts['exact'] = len(batch['examples'])-len(errors)
        if counts != Counter(group['counts']) or not errors.keys() <= indices:
            raise ValueError(f'changed scores for {path}/{name}: {counts}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--worker', nargs=2, action='append', required=True)
    parser.add_argument('--out', type=Path, help='export per-input outcomes for all ten paths')
    args = parser.parse_args()
    commands = dict(args.worker)
    if len(commands) != len(args.worker):
        parser.error('duplicate worker')
    batches = []
    for suffix in ('', '-fresh'):
        batch = published(suffix)
        if args.out and commands.keys() != batch['workers'].keys():
            parser.error('export requires the full published cohort')
        rows, histories, digest = campaign(batch['seed'])
        if rows != batch['examples'] or digest != batch['sha256']:
            raise ValueError('changed replay inputs')
        with ThreadPoolExecutor(max_workers=3) as pool:
            jobs = {key: pool.submit(observe, cmd, histories) for key, cmd in commands.items()}
            failures = {key: task.result() for key, task in jobs.items()}
        for path, failed in failures.items():
            validate(batch, path, failed)
        batches.append(dict(seed=batch['seed'], sha256=digest, failures=failures))
    if args.out:
        args.out.write_text(json.dumps(batches, indent=2, sort_keys=True)+'\n')
    else:
        for actual, expected in zip(batches, read('wide-flag-positions'), strict=True):
            expected['failures'] = {path: expected['failures'][path] for path in commands}
            if actual != expected:
                raise ValueError(f'changed per-input outcomes: {actual}')
        print('Verified both seeds for', ', '.join(commands))
