"""Rerun Kotlin on both archived cohorts, retaining non-replay failures."""
import argparse
from collections import Counter
import shlex
import subprocess
import sys
import tempfile
import importlib
import json
from pathlib import Path

from affine_history import measure
import reference as ref
from check_lua_sampling import FAMILIES, BATCHES

LAWS = ('float-transfer zero-projection float-collision float-plateau float-slots '
        'float-shrink float-midpoint float-verdict float-winner float-product '
        'float-product-search float-shape float-overflow float-thirds').split()
REPORT = Path('reports/kotlin-floats.json')


def run(command):
    results = {}
    previous = json.loads(REPORT.read_text())['laws']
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
                # Generation can now finish passing programs. Every failing
                # search still needs an unsupported shrink schedule.
                expected = Counter('exact' if step in replay or exp['result']['status']=='pass'
                                   else 'worker' for case in cases for name,_,exp in case if name==step)
                if g['counts'] != expected:
                    raise ValueError(key,step,g)
            before = previous[key]
            if any(before[k] != results[key][k] for k in ('seed','sha256','replay')):
                raise ValueError('changed Kotlin history',key)
            for name in replay:
                if before['counts'][name] != groups[name]['counts']:
                    raise ValueError('changed Kotlin replay',key,name)
            print(key,len(replay)*len(cases),flush=True)
    return dict(hegeltest=ref.h.__version__,libhegel=ref.h._native.version(),laws=results)


def sampling(command):
    for slug in ('float-copy','float-stream'):
        campaign = importlib.import_module(slug.replace('-','_')).campaign
        for suffix in ('','-fresh'):
            report = json.loads(Path(f'reports/kotlin-{slug}{suffix}.json').read_text())
            old = json.loads(Path(f'reports/{slug}{suffix}.json').read_text())
            rows,cases,digest = campaign(old['seed'])
            if (rows,digest) != (old['examples'],old['sha256']) or any(
                    report[k] != old[k] for k in ('examples','sha256','seed','libhegel','hegeltest')):
                raise ValueError('changed sampling cohort',slug,suffix)
            actual = measure(command,cases)
            if actual != report['workers']['kotlin'] or len(actual)!=9 or any(
                    group['counts'] != {'exact':12} for group in actual.values()):
                raise ValueError('sampling drift',slug,suffix,actual)
    with tempfile.TemporaryDirectory(dir='.') as directory:
        out = Path(directory)/'generation.json'
        for suffix,seed,count in BATCHES + [('-extra',1593433,32)]:
            subprocess.run([sys.executable,'differential.py','--seed',str(seed),'--cases',str(count),
                            '--vary-budget',*(v for family in FAMILIES for v in ('--family',family)),
                            '--out',str(out),'--worker',*shlex.split(command)],check=True)
            saved = Path(f'reports/kotlin-sampling{suffix}.json')
            if json.loads(out.read_text()) != json.loads(saved.read_text()):
                raise ValueError('sampling drift',seed)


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
    sampling(args.worker)
    updated = Path('reports/kotlin-floats-generated.json')
    if args.write:
        updated.write_text(json.dumps(report,indent=2)+'\n')
    elif json.loads(updated.read_text()) != report:
        raise ValueError('Kotlin float evidence drift')
