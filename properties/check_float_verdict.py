"""Replay the scalar float laws and isolate repairs from generation scores."""
import argparse
import json
from pathlib import Path

from affine_history import measure
import float_shape
import float_overflow
import float_thirds
import float_copy
import float_zero_search
import float_infinity
import float_sign
import float_verdict
import float_midpoint
import float_shrink
import float_winner

REPAIRED = {'go','java','typescript','racket','cpp-adapted'}


def before_scalar_cpp(test, slug, suffix, report, cases):
    before = json.loads(Path(f'reports/float-shape-before/{slug}{suffix}.json').read_text())
    for field in ('seed','examples','sha256','hegeltest','libhegel'):
        test.assertEqual(report[field], before[field])
    expected = before['workers']['cpp'].copy()
    for step, req, _ in cases[0]:
        if req.get('op') == 'replay':
            expected[step] = {'counts': {'exact':len(cases)}}
    test.assertEqual(report['workers'],dict(before['workers'],cpp=expected))
    return before


def prior(test, slug, suffix, report, cases):
    report = before_scalar_cpp(test,slug,suffix,report,cases)
    before = json.loads(Path(f'reports/float-verdict-before/{slug}{suffix}.json').read_text())
    for field in ('seed','examples','sha256','hegeltest','libhegel'):
        test.assertEqual(report[field], before[field])
    workers = before['workers'].copy()
    for name in REPAIRED:
        workers[name] = workers[name].copy()
        for step, req, _ in cases[0]:
            if req.get('op') == 'replay':
                workers[name][step] = {'counts': {'exact': len(cases)}}
    test.assertEqual(report['workers'], workers)
    return before


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--worker', nargs=2, action='append', required=True)
    args = parser.parse_args()
    histories = []
    for law in (float_shrink, float_midpoint, float_verdict, float_winner, float_shape, float_overflow, float_thirds):
        slug = law.__name__.replace('_','-')
        for suffix in ('','-fresh'):
            saved = json.loads(Path(f'reports/{slug}{suffix}.json').read_text())
            rows, cases, digest = law.campaign(saved['seed'])
            if rows != saved['examples'] or digest != saved['sha256']:
                raise ValueError((slug, suffix, 'changed inputs'))
            histories.extend([step for step in case if step[1].get('op') == 'replay'] for case in cases)
    signed = []
    infinity = []
    signs = []
    copies = []
    for suffix in ('','-fresh'):
        saved = json.loads(Path(f'reports/float-copy{suffix}.json').read_text())
        rows, cases, digest = float_copy.campaign(saved['seed'])
        if (rows,digest) != (saved['examples'],saved['sha256']):
            raise ValueError('float copy input drift')
        copies.extend(cases)
        saved = json.loads(Path(f'reports/float-zero-search{suffix}.json').read_text())
        rows,cases,digest = float_zero_search.campaign(saved['seed'])
        if (rows,digest) != (saved['examples'],saved['sha256']):
            raise ValueError('float zero search drift')
        current = json.loads(Path(f'reports/kotlin-float-zero-search{suffix}.json').read_text())
        if any(current[k] != saved[k] for k in ('seed','sha256','examples','hegeltest','libhegel')):
            raise ValueError('Kotlin signed ceiling cohort drift',suffix)
        signed.append((cases,dict(saved['workers'],kotlin=current['workers']['kotlin'])))
        saved = json.loads(Path(f'reports/float-infinity{suffix}.json').read_text())
        rows,cases,digest = float_infinity.campaign(saved['seed'])
        if (rows,digest) != (saved['examples'],saved['sha256']):
            raise ValueError('infinity cohort drift')
        update = json.loads(Path(f'reports/python-float-infinity{suffix}.json').read_text())
        if any(update[k] != saved[k] for k in ('seed','sha256','examples','hegeltest','libhegel')):
            raise ValueError('Python infinity cohort drift')
        infinity.append((cases,saved['workers'] | update['workers']))
        saved = json.loads(Path(f'reports/float-sign{suffix}.json').read_text())
        rows,cases,digest = float_sign.campaign(saved['seed'])
        if (rows,digest) != (saved['examples'],saved['sha256']):
            raise ValueError('infinity sign cohort drift')
        signs.append((cases,saved['workers']))
    for name, command in args.worker:
        for cases,workers in signs:
            actual = measure(command,cases)
            if {k:g['counts'] for k,g in actual.items()} != {k:g['counts'] for k,g in workers[name].items()}:
                raise ValueError('infinity sign drift',name,actual)
        for cases,workers in infinity:
            actual = measure(command,cases)
            if {k:g['counts'] for k,g in actual.items()} != {k:g['counts'] for k,g in workers[name].items()}:
                raise ValueError('infinity drift',name,actual)
        for cases,workers in signed:
            actual = measure(command,cases)
            if {k:g['counts'] for k,g in actual.items()} != {k:g['counts'] for k,g in workers[name].items()}:
                raise ValueError('signed ceiling drift',name,actual)
        generated = measure(command,copies)
        if len(generated) != 9 or any(g['counts'] != {'exact':24} for g in generated.values()):
            raise ValueError(name,generated)
        print(name, '216 float copy steps matched')
        groups = measure(command, histories)
        if len(groups) != 60 or any(
                g['counts'] != {'exact':143 if name in ('winner','successor') else 24}
                for name, g in groups.items()):
            raise ValueError((name, groups))
        print(name, '622 scalar replays, 336 scalar/singleton, 288 overflow and 432 thirds checks matched')


if __name__ == '__main__':
    main()
