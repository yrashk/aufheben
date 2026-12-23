"""Recheck every original input by family, keeping errors distinct from differences."""
import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import shlex
import subprocess

from differential import Campaign, h


def recheck(report, command):
    if (report['hegeltest'], report['libhegel']) != (h.__version__, h._native.version()):
        raise ValueError('different oracle versions')
    results = {}
    with subprocess.Popen(shlex.split(command), stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE, text=True) as worker:
        campaign = Campaign(worker, False)
        for batch in report['batches']:
            name = batch['family']
            if name in results or len(batch['inputs']) != batch['cases'] or not batch['inputs']:
                raise ValueError(('invalid survey batch', name))
            counts = Counter()
            first = {}
            for i, case in enumerate(batch['inputs']):
                diff = campaign.check(case)
                category = diff['category'] if diff else 'exact'
                counts[category] += 1
                if diff:
                    first.setdefault(category, dict(index=i, difference=diff))
            results[name] = dict(counts=counts, first=first)
        worker.stdin.close()
        if worker.wait():
            raise RuntimeError(command)
    return results


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('survey', type=Path)
    parser.add_argument('--worker', required=True)
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    if args.survey.resolve() == args.out.resolve():
        parser.error('choose a separate output file')
    data = args.survey.read_bytes()
    revision = subprocess.check_output(['git', 'rev-parse', 'HEAD'], text=True).strip()
    rows = recheck(json.loads(data), args.worker)
    report = dict(revision=revision, source=args.survey.name, sha256=hashlib.sha256(data).hexdigest(),
                  hegeltest=h.__version__, libhegel=h._native.version(), results=rows)
    args.out.write_text(json.dumps(report, indent=2) + '\n')
    print(sum(row['counts'].get('exact', 0) for row in rows.values()), 'exact matches')
