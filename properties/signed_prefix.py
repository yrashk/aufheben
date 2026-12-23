"""Change the number of signed choices read from one canonical recording."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from pathlib import Path
import subprocess

from counted_replay import oracle_check
from list_prefix import canonical
from signed_lists import examples, measure
import reference as ref


def probes(xs, bits, cut):
    # Appending a negative endpoint changes the total without changing
    # the prefix. It must be checked only if the callback actually reads it.
    bound = 1 << (bits-1)
    source = xs + [-bound]
    saved = canonical(tuple(source))
    for change, n, passing in [('extended', len(source), False),
                               ('restore', len(xs), False),
                               ('cut', cut, False), ('outside', cut, True)]:
        taken = source[:n]
        lo = min([0]+taken)
        hi = max([0]+taken)
        total = sum(taken)
        p = dict(kind='list', minimum=n, maximum=n, lo=lo, hi=hi,
                 fail_at=total-1, fail_through=total-int(passing))
        oracle_check(p, 0, saved, None if passing else [taken])
        constraints = dict(min_value=lo, max_value=hi, weights=None, shrink_towards=0)
        nodes = [dict(type='integer', value=x, was_forced=False, constraints=constraints) for x in taken]
        event = dict(phase='final', verdict='pass' if passing else 'fail',
                     draws=[taken], choice_nodes=nodes)
        yield change, dict(op='replay', program=p, blob=saved), dict(
            trace=[event], result=dict(blob=canonical(tuple(taken))))


def campaign(seed):
    inputs = examples(seed)
    cuts = []

    def draw(tc):
        cuts.append(tc.draw(ref.g.integers(0, 95)))

    ref.h.run(draw, seed=seed+1, test_cases=len(inputs), database=None, phases=[ref.h.Phase.generate])
    rows = [(group, xs, bits, k % len(xs)) for (group, xs, bits), k in zip(inputs, cuts, strict=True)]
    cases = [(g, list(probes(xs, bits, cut))) for g, xs, bits, cut in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--worker', nargs=2, action='append', required=True)
    parser.add_argument('--seed', type=int, default=8423121)
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    if len(dict(args.worker)) != len(args.worker):
        parser.error('duplicate worker')
    rows, cases, digest = campaign(args.seed)
    report = dict(hegeltest=ref.h.__version__, libhegel=ref.h._native.version(),
                  revision=subprocess.check_output(['git','rev-parse','HEAD'], text=True).strip(),
                  seed=args.seed, examples=rows, sha256=digest, workers={})
    with ThreadPoolExecutor(max_workers=4) as pool:
        jobs = {key: pool.submit(measure, cmd, cases) for key, cmd in args.worker}
        for key, job in jobs.items():
            groups = report['workers'][key] = job.result()
            print(key, sum(row['counts'].get('exact', 0) for g in groups.values()
                           for row in g.values()), '/', 4*len(rows), flush=True)
    args.out.write_text(json.dumps(report, indent=2)+'\n')
