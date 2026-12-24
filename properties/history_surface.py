"""Index public Python function entries without changing the scored histories."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys

import public_history as history

REPORTS = Path(__file__).resolve().parent/'reports'
OUTPUT = REPORTS/'python-history-surface.json'
PIN = 'd5c3c7388768de8c039a46bc09edb44344ec438f'


def instrument(programs,flag):
    data = ''.join(json.dumps([p for _,p,_ in steps])+'\n' for steps in programs)
    proc = subprocess.run([sys.executable,flag,history.DRIVER,'--entries'],input=data,
                          capture_output=True,text=True,check=True)
    if proc.stderr:
        raise ValueError(proc.stderr[:500])
    catalog,*rows = map(json.loads,proc.stdout.splitlines())
    results,visits = zip(*rows,strict=True)
    return catalog,list(results),visits


def add_law(matrix,name,law,seed):
    report = json.loads((REPORTS/f'public-{name}.json').read_text())
    if report['seed']!=seed or report['law']!=name:
        raise ValueError((name,'wrong primary report'))
    programs = [list(law(**row)) for row in history.examples(seed,law)]
    traces = [programs]
    entries = {}
    for origin,flag in [('original','-I'),('native','-S')]:
        catalog,outputs,visits = instrument(programs,flag)
        if matrix['functions'].setdefault(origin,catalog)!=catalog:
            raise ValueError((name,'inconsistent API inventory'))
        traces.append(outputs)
        entries[origin] = visits
    digest = hashlib.sha256(json.dumps(traces,sort_keys=True).encode()).hexdigest()
    if digest!=report['sha256']:
        raise ValueError((name,'instrumented history differs from published digest',digest))
    profiles = []
    subsets = {step:[] for step in report['subsets']}
    for steps,original,native in zip(programs,entries['original'],entries['native'],strict=True):
        if [key for key,_,_ in steps]!=list(subsets):
            raise ValueError((name,'missing, repeated or reordered subset'))
        for (key,_,_),a,b in zip(steps,original,native,strict=True):
            profile = dict(original=a,native=b)
            if profile not in profiles:
                profiles.append(profile)
            subsets[key].append(profiles.index(profile))
    matrix['laws'][name] = dict(seed=seed,sha256=digest,profiles=profiles,subsets=subsets)


def build():
    result = dict(hegeltest=history.ref.h.__version__,libhegel=history.ref.h._native.version(),
                  revision=PIN,functions={},laws={})
    for name,(law,seed) in history.laws.items():
        add_law(result,name,law,seed)
        print(name,flush=True)
    return result


if __name__=='__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--write',action='store_true')
    args = parser.parse_args()
    matrix = build()
    if args.write:
        OUTPUT.write_text(json.dumps(matrix,indent=2,ensure_ascii=False)+'\n')
    elif matrix!=json.loads(OUTPUT.read_text()):
        raise SystemExit('Python history function entries changed. Review before refreshing with --write.')
