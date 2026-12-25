"""Rebuild the C scalar and tuple float evidence, including generation and shrinking."""
import argparse
import importlib
import json
from pathlib import Path
import subprocess

from affine_history import measure
from float_transfer import SIGN, valid, stale
import reference as ref
import float_windows

LAWS = ('overflow-order float-shape float-overflow float-thirds float-collision '
        'float-transfer float-plateau zero-projection float-slots float-verdict '
        'float-midpoint float-shrink float-winner').split()
REPORT = Path('reports/c-floats-reduced.json')


def collect(worker, seed=None):
    # A raw nonzero magnitude below the binary32 minimum interrupts
    # before narrowing. At width 64 the identical recording is valid.
    minimum = []
    for sign in (0,SIGN):
        raw = sign | 1
        control = valid('wide',[(raw,64,raw,None)],True)
        minimum.append([control,stale('tiny',control,0,width=32)])
    for group in measure(worker,minimum).values():
        if group['counts']!={'exact':2}:
            raise ValueError(group)
    batches = {}
    for slug in LAWS:
        law = importlib.import_module(slug.replace('-','_'))
        for suffix in (('','-fresh') if seed is None else ('',)):
            key = slug+suffix
            saved = json.loads(Path(f'reports/{key}.json').read_text())
            current = saved['seed'] if seed is None else seed
            rows,cases,digest = law.campaign(current)
            if seed is None and (rows!=saved['examples'] or digest!=saved['sha256']):
                raise ValueError((key,'changed inputs'))
            replay = [n for n,q,_ in cases[0] if q.get('op')=='replay']
            groups = measure(worker,cases)
            if set(groups)!=set(saved['workers']['c']):
                raise ValueError((key,'changed subsets'))
            counts = {n:dict(g['counts']) for n,g in groups.items()}
            for name in counts:
                if counts[name]!={'exact':len(cases)}:
                    raise ValueError((key,name,groups[name]))
            batches[key] = dict(seed=current,sha256=digest,replay=replay,counts=counts)
    return dict(hegeltest=ref.h.__version__,libhegel=ref.h._native.version(),laws=batches)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--worker',default='../implementations/c/build/worker')
    parser.add_argument('--out',type=Path)
    parser.add_argument('--seed',type=int)
    args = parser.parse_args()
    if args.seed is not None and not args.out:
        parser.error('supply --out for a new seed')
    actual = collect(args.worker,args.seed)
    if args.out:
        actual['revision'] = subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip()
        args.out.write_text(json.dumps(actual,indent=2)+'\n')
    else:
        saved = json.loads(REPORT.read_text())
        del saved['revision']
        for suffix in ('','-fresh','-expanded','-extra','-varied'):
            windows = json.loads(Path(f'reports/c-float-windows{suffix}.json').read_text())
            if windows['failures'] or windows!=float_windows.campaign(args.worker,windows['seed'],windows['cases']):
                raise ValueError(('C float window drift',suffix))
        if actual!=saved:
            raise ValueError('C float evidence changed')
    print(sum(sum(b['counts'][n]['exact'] for n in b['replay']) for b in actual['laws'].values()),
          'replay checks matched')


if __name__=='__main__':
    main()
