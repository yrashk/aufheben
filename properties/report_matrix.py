"""Measure supplemental regression reports separately from ranked families."""
import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import hashlib
import json
from pathlib import Path
import subprocess

from differential import h, oracle, ref
from matrix import check
from recheck import cases, restore_seed


def prepare(paths):
    sources, examples = {}, []
    for path in paths:
        key = path.name
        if key in sources:
            raise ValueError(f"Duplicate report name {key}")
        data = path.read_bytes()
        report = json.loads(data)
        if (report.get('hegeltest'), report.get('libhegel')) != (h.__version__, h._native.version()):
            raise ValueError(f"{path} uses a different oracle")
        start = len(examples)
        for _, case in cases(report, None):
            case = dict(restore_seed(case), budget=case.get('budget', ref.OPTIONS['test_cases']))
            run = oracle.record(case['program'], case['seed'], case['budget'])
            expected = dict(trace=run['trace'], result=run['result'])
            examples.append((key, ref.encode(case), ref.encode(expected)))
        if len(examples) == start:
            raise ValueError(f"No examples in {path}")
        sources[key] = dict(sha256=hashlib.sha256(data).hexdigest(),
                            start=start, count=len(examples) - start)
    return sources, examples


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('reports', type=Path, nargs='+')
    ap.add_argument('--out', type=Path, required=True)
    ap.add_argument('--worker', nargs=2, action='append', metavar=('ID', 'COMMAND'), required=True)
    args = ap.parse_args()
    if len(dict(args.worker)) != len(args.worker):
        ap.error('Worker IDs must be unique')
    if args.out.resolve() in {p.resolve() for p in args.reports}:
        ap.error('Output would overwrite an input report')
    revision = subprocess.check_output(['git', 'rev-parse', 'HEAD'], text=True).strip()
    sources, examples = prepare(args.reports)
    results = {}
    with ThreadPoolExecutor(max_workers=3) as pool:
        tasks = {pool.submit(check, cmd, examples): name for name, cmd in args.worker}
        for task in as_completed(tasks):
            name = tasks[task]
            rows = results[name] = task.result()
            print(name, sum(r['matched'] for r in rows.values()), '/', len(examples), flush=True)
    report = dict(hegeltest=h.__version__, libhegel=h._native.version(), revision=revision,
                  sources=sources, workers=results)
    args.out.write_text(json.dumps(report, indent=2, sort_keys=True, allow_nan=False) + '\n')


if __name__ == '__main__':
    main()
