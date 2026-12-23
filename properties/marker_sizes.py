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


def equal_sizes(seed):
    """Cross a count limit without crossing the compression threshold."""
    rows = []

    def draw(tc):
        # Width 1..4, with sign, stays constant throughout each interval.
        values = [tc.draw(ref.g.integers(lo, hi)) for lo, hi in
                  [(1, 127), (129, 32767), (32769, 8388607), (8388609, 2147483647)]]
        phase = tc.draw(ref.g.integers(0, 127))
        rows.append((values, phase))

    ref.h.run(draw, seed=seed, test_cases=3, database=None, phases=[ref.h.Phase.generate])
    if len(rows) != 3:
        raise ValueError('missing size controls')
    for (values, phase), (size, counts) in zip(rows, [
            (1024, [95, 96, 97]), (1158, [96, 97, 102, 127, 128]), (1536, [128])]):
        for count in counts:
            width, extra = divmod(size - 6 - 8*count, count)
            xs = [values[width - 1 + (i < extra)] * (-1 if i % 3 else 1) for i in range(count)]
            shift = phase % count
            xs = xs[shift:] + xs[:shift]
            if len(tape(records(xs))) != size:
                raise ValueError('body length changed')
            yield count, size, 1 << 31, xs


def reduced_counts():
    """Remove all variation in the values and cross each rejected count by one."""
    cases = []
    for n in (66, 67, 96, 97):
        xs = [0]*n
        blob = canonical(tuple(xs))
        p = dict(kind='list', minimum=0, maximum=n, lo=0, hi=1, fail_at=0)
        oracle_check(p, 0, blob, [xs])
        req = dict(op='replay', program=p, blob=blob)
        cases.append((str(n), [('full', req, expected(p, xs, False))]))
    return cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


def campaign(seed=None):
    cases = []
    for n, size, bound, xs in (examples() if seed is None else equal_sizes(seed)):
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
        if seed is not None:
            # Consuming n-1 is independent of whether the first n-2 decisions
            # were forced. The tighter window changes only the verdict.
            taken = xs[:-1]
            for change, passing in [('required', False), ('outside', True)]:
                p = dict(kind='list', minimum=n-2, maximum=n-1, lo=-bound, hi=bound-1,
                         fail_at=sum(taken)-1, fail_through=sum(taken)-int(passing))
                oracle_check(p, 0, blob, None if passing else [taken])
                checks.append((change, dict(op='replay', program=p, blob=blob), expected(p, taken, passing)))
        cases.append((f'{n}-{size}', checks))
    digest = hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()
    return cases, digest


def battery(extended=False):
    cases, digests = [], {}
    for label, (rows, digest) in [
        ('size', campaign()), ('reduced', reduced_counts()),
        ('8423151', campaign(8423151)), ('8423159', campaign(8423159))
    ]:
        digests[label] = digest
        cases.extend((f'{label}/{name}', checks) for name, checks in rows)
    if extended:
        import marker_distances
        for seed in (8423161, 8423169):
            rows, digests[str(seed)] = marker_distances.campaign(seed)
            cases.extend((f'{seed}/{name}', checks) for name, checks in rows)
    return cases, digests


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--worker', nargs=2, action='append', required=True)
    parser.add_argument('--out', type=Path, required=True)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--distances', type=int, metavar='SEED')
    mode.add_argument('--extended', action='store_true')
    mode.add_argument('--battery', action='store_true')
    mode.add_argument('--reduced-counts', action='store_true')
    mode.add_argument('--equal-size-seed', type=int, help='vary entry counts at fixed byte sizes')
    args = parser.parse_args()
    if len(dict(args.worker)) != len(args.worker):
        parser.error('duplicate worker')
    if args.distances is not None:
        import marker_distances
        cases, digest = marker_distances.campaign(args.distances)
    elif args.battery or args.extended:
        cases, digest = battery(args.extended)
    elif args.reduced_counts:
        cases, digest = reduced_counts()
    else:
        cases, digest = campaign(args.equal_size_seed)
    report = dict(hegeltest=ref.h.__version__, libhegel=ref.h._native.version(),
                  revision=subprocess.check_output(['git','rev-parse','HEAD'], text=True).strip(),
                  sha256=digest, workers={})
    if args.distances is not None:
        report['seed'] = args.distances
    if args.equal_size_seed is not None:
        report["seed"] = args.equal_size_seed
    with ThreadPoolExecutor(max_workers=3) as pool:
        jobs = {k: pool.submit(measure, cmd, cases) for k, cmd in args.worker}
        for key, job in jobs.items():
            groups = job.result()
            row = report['workers'][key] = {
                name: {change: next(iter(r['counts'])) for change, r in checks.items()}
                for name, checks in groups.items()}
            print(key, sum(v == 'exact' for checks in row.values() for v in checks.values()), flush=True)
    args.out.write_text(json.dumps(report, indent=2)+'\n')
