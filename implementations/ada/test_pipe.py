"""Keep stdin open while waiting for each complete Ada worker response."""
import json
from pathlib import Path
import select
import subprocess


def main():
    exe = Path(__file__).parent / 'build' / 'worker'
    message = json.dumps(dict(op='replay', blob='AAEAAAAACgEAAAAA',
                              program=dict(kind='integer', lo=0, hi=0, fail_at=0)))
    with subprocess.Popen([exe], text=True, stdin=subprocess.PIPE, stdout=subprocess.PIPE) as worker:
        for width in (499, 500, 501, 1000, 2000, 4000, 4096, 8192):
            print(message.ljust(width), file=worker.stdin, flush=True)
            if not select.select([worker.stdout], [], [], 5)[0]:
                raise TimeoutError(f'No response for a {width}-character line')
            result = json.loads(worker.stdout.readline())
            if result['event']['draws'] != [0] or result['event']['verdict'] != 'fail':
                raise ValueError(result)
        for program in (dict(kind='integer'), dict(kind='affine', scale=2, offset=1), dict(kind='counted')):
            request = dict(op='replay', program=dict(program, lo=0, hi=0), blob='AAEAAAAACgEAAAAA')
            print(json.dumps(request), file=worker.stdin, flush=True)
            if not json.loads(worker.stdout.readline()).get('error'):
                raise ValueError(('removed predicate', request))
        worker.stdin.close()
        if worker.wait():
            raise RuntimeError('Ada worker failed')


if __name__ == '__main__':
    main()
