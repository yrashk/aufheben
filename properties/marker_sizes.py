"""Distinguish element limits from encoding limits around 1,024 bytes."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from pathlib import Path
import subprocess

from counted_replay import oracle_check
import reference as ref
from signed_lists import measure
from variable_markers import canonical, expected, records, tape


def examples():
    for count, bound in [(96, 1 << 23), (102, 1 << 15)]:
        for size in (1023, 1024, 1025, 1026):
            # Replacing a three-byte reading by a two-byte one (or two
            # by one) moves the byte boundary without moving a marker.
            start, small = (-8000000, -30000) if count == 96 else (-30000, -100)
            values = [start+i for i in range(count)]
            shorten = len(tape(records(values))) - size
            values[:shorten] = [small+i for i in range(shorten)]
            if len(tape(records(values))) != size:
                raise ValueError('wrong body length')
            yield count, size, bound, values


def campaign():
    cases = []
    for n, size, bound, xs in examples():
        blob = canonical(tuple(xs))
        checks = []
        for change, length in [('full', n), ('shorter', n-1)]:
            taken = xs[:length]
            p = dict(kind='list', minimum=0, maximum=length, lo=-bound, hi=bound-1,
                     fail_at=sum(taken))
            # At the shorter maximum an old continuation becomes a forced
            # stop and the final value is left unused.
            oracle_check(p, 0, blob, [taken])
            checks.append((change, dict(op='replay', program=p, blob=blob), expected(p, taken, False)))
        cases.append((f'{n}-{size}', checks))
    digest = hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()
    return cases, digest


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--worker', nargs=2, action='append', required=True)
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    if len(dict(args.worker)) != len(args.worker):
        parser.error('duplicate worker')
    cases, digest = campaign()
    report = dict(hegeltest=ref.h.__version__, libhegel=ref.h._native.version(),
                  revision=subprocess.check_output(['git','rev-parse','HEAD'], text=True).strip(),
                  sha256=digest, workers={})
    with ThreadPoolExecutor(max_workers=3) as pool:
        jobs = {k: pool.submit(measure, cmd, cases) for k, cmd in args.worker}
        for key, job in jobs.items():
            groups = job.result()
            row = report['workers'][key] = {
                name: {change: next(iter(r['counts'])) for change, r in checks.items()}
                for name, checks in groups.items()}
            print(key, sum(v == 'exact' for checks in row.values() for v in checks.values()), flush=True)
    args.out.write_text(json.dumps(report, indent=2)+'\n')
