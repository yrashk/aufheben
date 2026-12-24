"""Keep individual divergent choices visible, including changed candidate values."""
import argparse
import json
from pathlib import Path
import shlex
import subprocess

from affine_history import ref
from conformance import compare, request
from recheck import cases
from shifted_tail import campaign
from tail_sweep import campaign as sweep


ROOT = Path(__file__).parent / 'reports'


def observe(command, wide=False):
    failures = {}
    with subprocess.Popen(shlex.split(command), text=True, stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE) as worker:
        historical = list(cases(json.loads((ROOT/'shifted-window.json').read_text()), None))
        for index in ([] if wide else [50, 85]):
            _, q = historical[index]
            expected = ref.record(q['program'], q['seed'], budget=q['budget'])
            diff = compare(expected, request(worker, q))
            if diff:
                failures.setdefault('historical', {})[str(index)] = diff
        generate, seeds = (sweep, [1501777, 1501973]) if wide else (campaign, [1501471, 1501633])
        for seed in seeds:
            _, histories, _ = generate(seed)
            for index, history in enumerate(histories):
                for step, q, expected in history:
                    diff = compare(expected, request(worker, q))
                    if diff:
                        failures.setdefault(str(seed), {}).setdefault(step, {})[str(index)] = diff
        worker.stdin.close()
        if worker.wait():
            raise RuntimeError(command)
    return failures


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--worker', nargs=2, action='append', required=True)
    parser.add_argument('--out', type=Path)
    parser.add_argument('--sweep', action='store_true')
    args = parser.parse_args()
    results = {name: observe(command, args.sweep) for name, command in args.worker}
    if args.out:
        cohort = {'cobol', 'kotlin-before', 'kotlin'} if args.sweep else {'cobol', 'kotlin'}
        if set(results) != cohort:
            parser.error('export the entire comparison cohort')
        args.out.write_text(json.dumps(results, indent=2, sort_keys=True)+'\n')
    else:
        name = 'tail-sweep-positions.json' if args.sweep else 'shifted-tail-positions.json'
        published = json.loads((ROOT/name).read_text())
        for key, failed in results.items():
            if failed != published[key]:
                raise ValueError((key, failed))
