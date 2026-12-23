"""Replay independently shortened child streams against the complete failure."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import shlex
import subprocess

from conformance import request
from counted_replay import oracle_check
from differential import h, oracle, ref
from recheck import replay_difference


def probes():
    # Truncate at each child boundary. In the second schedule the other
    # child has already drawn, so the two cursors must remain independent.
    for seed in (100, 0, 2**64-1):
        for steps in (
            [['clone', 0], ['int', 1], ['boolean', 1], ['clone', 1], ['int', 2]],
            [['clone', 0], ['clone', 0], ['int', 2], ['int', 1], ['int', 2]],
        ):
            source = dict(kind='streams', lo=-10, hi=10, fail_at=-100, steps=steps)
            full = oracle.record(source, seed, budget=1)
            blob = full['result']['blob']
            for stop in range(1, len(steps)+1):
                p = dict(source, steps=steps[:stop])
                # Explicit reproduction omits choice observations. Regenerate
                # just the consumed prefix and check its public draws against
                # reproduction on the original, longer tape.
                short = oracle.record(p, seed, budget=1)
                replay = ref.record(p, seed, blob)['result']
                if replay['status'] != 'fail' or replay['draws'] != short['result']['draws']:
                    raise ValueError(('inconsistent replay', p, seed, replay, short['result']))
                yield dict(seed=seed, source=source, stop=stop, blob=blob,
                           consumed=short['result']['blob'], draws=replay['draws']), short
            for extra in ([['int', steps[-1][1]]], [['clone', 0], ['int', 3]]):
                p = dict(source, steps=steps+extra)
                oracle_check(p, seed, blob, None)
                yield dict(seed=seed, source=source, extra=extra, blob=blob), None


def check(command, examples):
    errors = []
    with subprocess.Popen(shlex.split(command), text=True, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE) as worker:
        for i, (case, run) in enumerate(examples):
            source = case['source']
            steps = source['steps']
            edited = steps[:case['stop']] if run else steps+case['extra']
            req = dict(op='replay', program=dict(source, steps=edited), blob=case['blob'])
            response = request(worker, req)
            if run:
                diff = replay_difference(ref.encode(run), response)
            else:
                error = response.get('error')
                diff = None if isinstance(error, str) and error else dict(category='accepted-exhaustion')
            if diff:
                errors.append(dict(index=i, **diff))
        worker.stdin.close()
        if worker.wait():
            raise RuntimeError(command)
    return dict(matched=len(examples)-len(errors), differences=errors)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--worker', action='append', nargs=2, required=True)
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    commands = dict(args.worker)
    if len(commands) != len(args.worker):
        parser.error('duplicate worker')
    examples = list(probes())
    report = dict(hegeltest=h.__version__, libhegel=h._native.version(),
                  revision=subprocess.check_output(['git', 'rev-parse', 'HEAD'], text=True).strip(),
                  cases=[case for case, _ in examples], workers={})
    with ThreadPoolExecutor(max_workers=3) as pool:
        results = {name: pool.submit(check, cmd, examples) for name, cmd in commands.items()}
        for name, result in results.items():
            row = report['workers'][name] = result.result()
            print(name, row['matched'], '/', len(examples), flush=True)
    args.out.write_text(json.dumps(report, sort_keys=True, indent=2)+'\n')


if __name__ == '__main__':
    main()
