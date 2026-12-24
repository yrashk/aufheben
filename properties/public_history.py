"""Run isolated public histories, verifying the original before comparing native observations."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys

from conformance import difference
from list_prefix import canonical
import reference as ref

DRIVER = Path(__file__).resolve().parents[1]/'baselines/python_history.py'


def examples(seed):
    rows = []
    def draw(tc):
        k = tc.draw(ref.g.integers(2,4095))
        inner = tc.draw(ref.g.integers(0,2**31-1))
        budget = tc.draw(ref.g.integers(1,20))
        rows.append(dict(k=k,seed=inner,budget=budget))
    ref.h.run(draw,seed=seed,test_cases=4,database='',phases=[ref.h.Phase.generate])
    if len(rows)!=4:
        raise ValueError('missing histories')
    return rows


def observed(p,calls,events,finals,exception):
    records = []
    for phase,x in events+[(None,x) for x in finals]:
        status = 'passed' if 'threshold' in p and x<p['threshold'] else 'failed'
        limits = dict(min_value=p['lo'],max_value=p['hi'],shrink_towards=0,weights=None)
        node = dict(type='integer',value=x,constraints=limits,was_forced=False)
        records.append([phase,status,{'x_1':x},[node]])
    return dict(calls=calls,events=records,hints=[canonical((x,)) for x in finals],
                failures=[[exception(x),[str(x)]] for x in finals])


def database(k,seed,budget):
    for step,key,lo,hi,t,phases,calls,visits in [
        ('store','A',k,k,k,'generate',[k]*6,[('generate',k)]),
        ('aligned','A',0,k,1,'reuse shrink',[k,k],[('reuse',k)]),
        ('replace','A',0,1,1,'reuse shrink',[1,1,0,1],[('reuse',1),('shrink',0)]),
        ('isolate','B',0,k,k,'reuse',[],[]),
        ('revive','A',0,k,k,'reuse',[1,k,k],[('reuse',1),('reuse',k)]),
        ('repeat','A',0,k,k,'reuse',[k,k],[('reuse',k)]),
        ('clear','A',0,k,k+1,'reuse',[k],[('reuse',k)]),
        ('empty','A',0,k,1,'reuse',[],[]),
        ('primary','C',1,1,1,'generate',[1]*6,[('generate',1)]),
        ('no-secondary','C',0,k,k,'reuse',[1],[('reuse',1)]),
    ]:
        p = dict(key=key,lo=lo,hi=hi,threshold=t,phases=phases.split(),seed=seed,budget=budget)
        finals = [calls[-1]] if calls and calls[-1]>=t else []
        yield step,p,observed(p,calls,visits,finals,lambda x:'AssertionError')


    # Use the actual store hint in each process, after deleting the database entry.
    for step,t in [('recorded',k),('repaired',k+1)]:
        p = dict(lo=0,hi=k,seed=seed,budget=budget,threshold=t,recording=0,phases=['generate'])
        failed = t==k
        yield step,p,dict(calls=[k]*(1 if failed else 4),events=[],hints=[],
                          failures=[['AssertionError',[str(k)]]] if failed else [['DidNotReproduce',[]]])


def origins(k,**_):
    for side,lo in [('positive',k-2),('negative',-k)]:
        hi = lo+1
        small,large = sorted((lo,hi),key=abs)
        for inner in (0,3):
            first,other = (hi,lo) if inner==0 else (lo,hi)
            for name,multiple in [('generate',True),('single',False),('multiple',True),('collapse',True)]:
                phases = ['generate'] if name=='generate' else ['generate','shrink']
                p = dict(lo=lo,hi=hi,seed=inner,budget=1,stop=False,multiple=multiple,
                         collapse=name=='collapse',phases=phases)
                calls = [first]*6
                visits = [('generate',first)]
                finals = [first]
                if name!='generate':
                    visits.append(('shrink',other))
                    finals = [large,small] if name=='multiple' else [small]
                    if name=='collapse':
                        calls += [other,small]
                    else:
                        calls += [other]*(2 if first==large or multiple else 1)+[hi,lo]
                def exception(x):
                    return 'ValueError' if x==lo or p['collapse'] else 'IndexError'
                step = '-'.join([side,'lower' if first==lo else 'upper',name])
                yield step,p,observed(p,calls,visits,finals,exception)


def execute(histories,flag):
    data = ''.join(json.dumps([p for _,p,_ in history])+'\n' for history in histories)
    proc = subprocess.run([sys.executable,flag,DRIVER],input=data,capture_output=True,text=True,check=True)
    if proc.stderr:
        raise ValueError(proc.stderr[:500])
    return [json.loads(line) for line in proc.stdout.splitlines()]


def run(law,seed,subset=None):
    rows = examples(seed)
    histories = [list(law(**row)) for row in rows]
    original,native = (execute(histories,flag) for flag in ('-I','-S'))
    groups = {}
    for i,(history,oracle,actual) in enumerate(zip(histories,original,native,strict=True)):
        for (name,p,expected),a,b in zip(history,oracle,actual,strict=True):
            diff = difference(expected,a)
            if diff:
                raise ValueError((name,p,diff))
            if subset and name!=subset:
                continue
            group = groups.setdefault(name,dict(exact=0,total=0))
            group['total'] += 1
            diff = difference(a,b)
            # Empty callbacks alone cannot establish key isolation or deletion.
            if 'unreached' in b or (law==database and name in ('isolate','empty') and not actual[1]['calls']):
                group['unreached'] = group.get('unreached',0)+1
            elif diff:
                group.setdefault('first',dict(index=i,field=diff[0],original=a,native=b))
            else:
                group['exact'] += 1
    if not groups:
        raise ValueError('unknown subset')
    digest = hashlib.sha256(json.dumps([histories,original,native],sort_keys=True).encode()).hexdigest()
    if law==origins:
        rows = [dict(k=row['k']) for row in rows]
    return dict(law=law.__name__,seed=seed,examples=rows,hegeltest=ref.h.__version__,
                libhegel=ref.h._native.version(),sha256=digest,subsets=groups)


if __name__=='__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('law',choices=['database','origins'])
    parser.add_argument('--seed',type=int,default=1530101)
    parser.add_argument('--subset')
    args = parser.parse_args()
    print(json.dumps(run(globals()[args.law],args.seed,args.subset),indent=2))
