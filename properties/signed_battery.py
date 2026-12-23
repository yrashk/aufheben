"""Run old signed replay witnesses alongside variable-length prefix checks."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from pathlib import Path
import subprocess

from long_list_recording import witness
import reference as ref
import signed_lists
import signed_prefix


def battery():
    run = witness()
    saved = run['result']['blob']
    req = dict(op='replay', program=run['program'], blob=saved)
    cases = [('historical', [('original', req, ref.encode(run))])]
    manifest = {}
    for seed in (8423121, 8423129):
        for label, module in [('signed', signed_lists), ('prefix', signed_prefix)]:
            name = f'{label}-{seed}'
            rows, probes, digest = module.campaign(seed)
            manifest[name] = dict(sha256=digest, start=len(cases), count=len(rows))
            if label == 'prefix':
                # Signed lists already supply the inputs. Preserve the
                # consumed lengths independently so a changed cut is visible.
                manifest[name]['cuts'] = [n for _, _, _, n in rows]
            cases.extend((f'{name}/{group}', checks) for group, checks in probes)
            if seed == 8423121 and label == 'prefix':
                _, xs, bits, cut = rows[41]
                # One contiguous deletion reduces the 50-item failure
                # to the shared Blood and Clever regression.
                short = xs[:4]+xs[18:cut]
    cases.append(('reduced-prefix', list(signed_lists.probes(short, 32))))
    digest = hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()
    return dict(signed_batches=manifest, sha256=digest, reduced=short), cases


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--worker', nargs=2, action='append', required=True)
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    if len(dict(args.worker)) != len(args.worker):
        parser.error('duplicate worker')
    manifest, cases = battery()
    report = dict(**manifest, hegeltest=ref.h.__version__, libhegel=ref.h._native.version(),
                  revision=subprocess.check_output(['git','rev-parse','HEAD'], text=True).strip(),
                  workers={})
    with ThreadPoolExecutor(max_workers=4) as pool:
        jobs = {key: pool.submit(signed_lists.measure, cmd, cases) for key, cmd in args.worker}
        for key, job in jobs.items():
            groups = report['workers'][key] = job.result()
            print(key, sum(row['counts'].get('exact', 0) for g in groups.values()
                           for row in g.values()), '/', sum(len(p) for _, p in cases), flush=True)
    args.out.write_text(json.dumps(report, indent=2)+'\n')
