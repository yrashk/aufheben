"""Rerun Kotlin on both archived cohorts, retaining non-replay failures."""
import argparse
import importlib
import json
from pathlib import Path

from affine_history import measure
import reference as ref

LAWS = ('float-transfer zero-projection float-collision float-plateau float-slots '
        'float-shrink float-midpoint float-verdict float-winner float-product '
        'float-product-search float-shape float-overflow float-thirds').split()
REPORT = Path('reports/kotlin-floats.json')


def run(command):
    results = {}
    for slug in LAWS:
        campaign = importlib.import_module(slug.replace('-', '_')).campaign
        for suffix in ('','-fresh'):
            key = slug + suffix
            old = json.loads(Path(f'reports/{key}.json').read_text())
            rows,cases,digest = campaign(old['seed'])
            if (rows,digest) != (old['examples'],old['sha256']):
                raise ValueError(key, 'input drift')
            groups = measure(command,cases)
            replay = [name for name,req,_ in cases[0] if req.get('op') == 'replay']
            results[key] = dict(seed=old['seed'],sha256=digest,replay=replay,
                                counts={k:g['counts'] for k,g in groups.items()})
            for step,g in groups.items():
                expected = {'exact':len(cases)} if step in replay else old['workers']['kotlin'][step]['counts']
                if g['counts'] != expected:
                    raise ValueError(key,step,g)
            print(key,len(replay)*len(cases),flush=True)
    return dict(hegeltest=ref.h.__version__,libhegel=ref.h._native.version(),laws=results)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--worker',default='sh ../implementations/kotlin/worker.sh')
    parser.add_argument('--write',action='store_true')
    args = parser.parse_args()
    report = run(args.worker)
    from float_thirds import campaign
    extra = json.loads(Path('reports/kotlin-thirds-extra.json').read_text())
    rows,cases,digest = campaign(1592377)
    if (extra['seed'],extra['examples'],extra['sha256']) != (1592377,rows,digest):
        raise ValueError('Kotlin extra seed drift')
    actual = measure(args.worker,cases)
    if actual != extra['workers']['kotlin'] or any(
            group['counts'] != {'exact':12} for group in actual.values()):
        raise ValueError('Kotlin extra replay drift')
    if args.write:
        REPORT.write_text(json.dumps(report,indent=2)+'\n')
    elif json.loads(REPORT.read_text()) != report:
        raise ValueError('Kotlin float evidence drift')
