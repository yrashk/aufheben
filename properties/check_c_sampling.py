"""Repeat generation, subnormal replay and float copy histories in native C."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile

from affine_history import measure
from check_lua_sampling import BATCHES, FAMILIES
import float_copy
import float_stream
import subnormal_stream

WORKER = '../implementations/c/build/worker'
CAMPAIGNS = BATCHES + [('-varied',1608437,64),('-extra',1608581,64)]


def main():
    for law in (float_stream,subnormal_stream,float_copy):
        slug = law.__name__.replace('_','-')
        original = slug+'-repaired' if law is float_copy else slug
        for suffix in ('','-fresh'):
            before = json.loads(Path(f'reports/{original}{suffix}.json').read_text())
            after = json.loads(Path(f'reports/c-{slug}{suffix}.json').read_text())
            rows,cases,digest = law.campaign(before['seed'])
            if (rows!=before['examples'] or digest!=before['sha256'] or any(
                    before[k]!=after[k] for k in ('seed','sha256','examples','hegeltest','libhegel'))):
                raise ValueError(('changed cohort',slug,suffix))
            groups = measure(WORKER,cases)
            if (after['workers']!={'c':groups} or groups.keys()!=before['workers']['c'].keys()
                    or any(row['counts']!={'exact':12} for row in groups.values())):
                raise ValueError(('C history drift',slug,suffix,groups))
    distinct = set()
    with tempfile.TemporaryDirectory(dir='.') as tmp:
        out = Path(tmp)/'sampling.json'
        for suffix,seed,count in CAMPAIGNS:
            subprocess.run([sys.executable,'differential.py','--seed',str(seed),'--cases',str(count),
                            '--vary-budget',*(v for family in FAMILIES for v in ('--family',family)),
                            '--out',str(out),'--worker',WORKER],check=True)
            actual = json.loads(out.read_text())
            if actual!=json.loads(Path(f'reports/c-sampling{suffix}.json').read_text()):
                raise ValueError(('C generation drift',seed))
            for batch in actual['batches']:
                if batch['failures'] or len(batch['inputs'])!=count:
                    raise ValueError((seed,batch['family']))
                distinct.update(json.dumps(i,sort_keys=True) for i in batch['inputs'])
    if len(distinct)!=2267:
        raise ValueError(('changed overlap',len(distinct)))


if __name__=='__main__':
    main()
