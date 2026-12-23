"""Exercise the same one-choice tape with a failing, passing and absent predicate."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import shlex
import subprocess

from conformance import request
from counted_replay import oracle_check
from recheck import ref, replay_difference


def probes():
    data = json.loads((Path(__file__).parent / 'reports/removed-predicate-before.json').read_text())
    for item in data['cases']:
        req = item['request']
        program, blob = req['program'], req['blob']
        if program['kind'] not in ('integer', 'affine'):
            continue
        threshold = program.get('offset', 0)
        failing = dict(program, fail_at=threshold)
        passing = dict(program, fail_at=threshold + 1)
        expected = ref.record(failing, 0)
        if expected['result']['blob'] != blob:
            raise ValueError('stale minimal tape')
        oracle_check(failing, 0, blob, [threshold])
        oracle_check(passing, 0, blob, None)
        oracle_check(program, 0, blob, None)
        yield req, failing, passing, expected


def check(response, expected, verdict):
    error = response.get('error')
    if isinstance(error, str) and error:
        if verdict == 'removed':
            return 'rejected'
        if verdict == 'pass':
            # DidNotReproduce alone cannot verify the event or consumption.
            return {'unverified': error}
    if verdict == 'removed':
        raise ValueError(('accepted removed predicate', response))
    target = dict(expected, trace=[dict(expected['trace'][-1], verdict=verdict)])
    diff = replay_difference(target, response)
    if diff:
        raise ValueError(diff)
    return verdict


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--worker', action='append', nargs=2, required=True)
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    if len(dict(args.worker)) != len(args.worker):
        parser.error('duplicate worker id')
    cases = list(probes())

    def run(pair):
        name, cmd = pair
        results = {}
        with subprocess.Popen(shlex.split(cmd), stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              text=True) as worker:
            for req, failing, passing, expected in cases:
                program = req['program']
                row = results[program['kind']] = {}
                for verdict, p in [('fail', failing), ('pass', passing), ('removed', program)]:
                    response = request(worker, dict(req, program=p))
                    try:
                        row[verdict] = check(response, expected, verdict)
                    except ValueError as error:
                        raise ValueError((name, p, verdict, error.args)) from error
        return name, results

    with ThreadPoolExecutor(max_workers=4) as pool:
        workers = dict(pool.map(run, args.worker))
    result = dict(revision=subprocess.check_output(['git', 'rev-parse', 'HEAD'], text=True).strip(),
                  hegeltest=ref.h.__version__, libhegel=ref.h._native.version(),
                  requests=[req for req, *_ in cases], workers=workers)
    args.out.write_text(json.dumps(result, indent=2, sort_keys=True) + '\n')
    for kind in ('integer', 'affine'):
        print(kind, sum(row[kind]['pass'] == 'pass' for row in workers.values()),
              'passing events verified across', len(workers), 'workers')


if __name__ == '__main__':
    main()
