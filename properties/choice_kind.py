"""Pair a valid integer with a different choice kind in either order."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import struct
import subprocess

from wide_replay import envelope, event, measure, oracle_check, ref, tape


def alternative(kind, x):
    # A zero or one can be represented by all of these types. None is an integer.
    if kind == 'boolean':
        return bytes([1, x])
    if kind == 'float':
        return b'\2' + struct.pack('<d', x)
    if kind == 'bytes':
        return b'\3' + struct.pack('<IB', 1, x)
    if kind == 'string':
        return b'\4' + struct.pack('<II', 1, x)
    if kind == 'clone':
        return b'\5' + tape(x)
    raise ValueError(kind)


def examples():
    for kind in ('boolean', 'float', 'bytes', 'string', 'clone'):
        for x in (0, 1):
            for compressed in (False, True):
                yield dict(kind=kind, value=x, compressed=compressed)


def probes(case):
    x = case['value']
    p = dict(kind='integer', lo=0, hi=1, fail_at=x, fail_through=x)
    raw = tape(x)
    integer = raw[4:]
    other = alternative(case['kind'], x)
    pair = (2).to_bytes(4, 'little')
    for name, data, verdict in [
        ('original', raw, 'fail'),
        ('unused', pair + integer + other, 'fail'),
        ('first', pair + other + integer, None),
        ('alone', raw[:4] + other, None),
    ]:
        blob = envelope(data, case['compressed'])
        oracle_check(p, 0, blob, [x] if verdict else None)
        req = dict(op='replay', program=p, blob=blob)
        yield name, req, event(p, x, verdict) if verdict else None, raw


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--worker', nargs=2, action='append', required=True)
    parser.add_argument('--envelope', choices=['both','raw','compressed'], default='both')
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    if len(dict(args.worker)) != len(args.worker):
        parser.error('duplicate worker')
    cases = [case for case in examples() if args.envelope == 'both'
             or case['compressed'] == (args.envelope == 'compressed')]
    report = dict(hegeltest=ref.h.__version__, libhegel=ref.h._native.version(),
                  revision=subprocess.check_output(['git','rev-parse','HEAD'], text=True).strip(),
                  examples=cases, workers={})
    requests = [list(probes(case)) for case in cases]
    with ThreadPoolExecutor(max_workers=3) as pool:
        tasks = {key: pool.submit(measure, cmd, requests) for key, cmd in args.worker}
        for key, task in tasks.items():
            row = report['workers'][key] = task.result()
            print(key, row['matched'], '/', len(cases), flush=True)
    args.out.write_text(json.dumps(report, indent=2, sort_keys=True)+'\n')


if __name__ == '__main__':
    main()
