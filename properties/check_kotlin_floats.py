"""Check Kotlin generation, replay and bounded scalar shrinking against archived inputs."""
import argparse
import shlex
import subprocess
import sys
import tempfile
import importlib
import json
from pathlib import Path

from affine_history import measure
import float_windows
from check_lua_sampling import FAMILIES, BATCHES

LAWS = ('float-transfer zero-projection float-collision float-plateau float-slots '
        'float-shrink float-midpoint float-verdict float-winner float-product '
        'float-product-search float-shape float-overflow float-thirds').split()
REPORT = Path('reports/kotlin-floats.json')


def run(command):
    generated = json.loads(Path('reports/kotlin-floats-generated.json').read_text())['laws']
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
            before = generated[key]
            for archive in (previous[key],before):
                if (archive['replay'],archive['seed'],archive['sha256']) != (replay,old['seed'],digest):
                    raise ValueError('changed Kotlin history',key)
                if any(archive['counts'][step] != groups[step]['counts'] for step in replay):
                    raise ValueError('changed Kotlin replay',key)
            if slug in ('float-shrink','float-midpoint'):
                check_update(key,old,groups)
            elif before['counts'] != {step:g['counts'] for step,g in groups.items()}:
                raise ValueError('Kotlin float evidence drift',key)
            print(key,len(replay)*len(cases),flush=True)


def check_update(key,old,groups):
    updated = json.loads(Path(f'reports/kotlin-{key}.json').read_text())
    if any(updated[k] != old[k] for k in ('seed','sha256','examples','hegeltest','libhegel')):
        raise ValueError('different Kotlin cohort',key)
    if (groups != updated['workers']['kotlin'] or set(groups) != set(old['workers']['kotlin'])
            or any(g['counts'] != {'exact':12} for g in groups.values())):
        raise ValueError('Kotlin search drift',key,groups)


def sampling(command):
    for slug in ('float-copy','float-stream','float-zero-search'):
        campaign = importlib.import_module(slug.replace('-','_')).campaign
        for suffix in ('','-fresh'):
            report = json.loads(Path(f'reports/kotlin-{slug}{suffix}.json').read_text())
            old = json.loads(Path(f'reports/{slug}{suffix}.json').read_text())
            rows,cases,digest = campaign(old['seed'])
            if (rows,digest) != (old['examples'],old['sha256']) or any(
                    report[k] != old[k] for k in ('examples','sha256','seed','libhegel','hegeltest')):
                raise ValueError('changed sampling cohort',slug,suffix)
            actual = measure(command,cases)
            if actual != report['workers']['kotlin'] or len(actual)!=len(cases[0]) or any(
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
    args = parser.parse_args()
    run(args.worker)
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
    for suffix,seed,count in [('',1586501,128),('-fresh',1586699,128),
                              ('-expanded',1586981,1024),('-extra',1594403,256)]:
        saved = json.loads(Path(f'reports/kotlin-float-windows{suffix}.json').read_text())
        if saved['failures'] or float_windows.campaign(args.worker,seed,count) != saved:
            raise ValueError('Kotlin float windows drift',seed)
