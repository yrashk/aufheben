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


def pool(k,seed,budget):
    n = 2+(k-2)%5
    decision = 2+(budget-1)%min(n-1,2)
    for mode in ('inside','after','exhaust'):
        yield mode,dict(items=list(range(n)),decision=decision,mode=mode,seed=seed,
                        budget=1,phases=['generate']),None


def verify_pool(history,results):
    prefix = None
    for (mode,p,_),result in zip(history,results,strict=True):
        if result['failures'] or result['hints'] or len(result['calls'])!=1:
            raise ValueError('pool run did not finish')
        case, = result['calls']
        items = p['items']
        n = len(items)
        visited = case['candidates']
        if (len(set(visited))!=len(visited) or not set(visited)<=set(items) or
                len(visited)!=(min(n,3) if mode=='exhaust' else p['decision'])):
            raise ValueError('invalid candidate sequence')
        if prefix is None:
            prefix = visited
        if visited[:len(prefix)]!=prefix or case['attempts']!=2:
            raise ValueError('retry changed')
        taken = visited[-1:] if mode=='after' else []
        if case['taken']!=taken or sorted(taken+case['drain'])!=items:
            raise ValueError('pool conservation')
        if case['sizes']!=[n,n-len(taken),0,0]:
            raise ValueError('wrong invariant timing')
        phase,status,nodes = result['events'][0]
        if len(result['events'])!=1 or (phase,status)!=('generate','passed') or not nodes:
            raise ValueError('missing pool observation')


def search(k,seed,budget):
    hi = 1000000+k-2
    p = dict(lo=0,hi=hi,score=1,seed=seed,budget=13,phases=['generate','target'])
    base = ref.record(dict(kind='integer',lo=0,hi=hi),seed,budget=13)
    xs = [e['draws'][0] for e in base['trace']]
    best = max(xs[:10])
    if best<1 or best+3>hi or xs[:11].count(best)!=1:
        raise ValueError('need a unique interior maximum')
    for step,q in [('plain',dict(p,phases=['generate'])),('climb',p),
                   ('displace',dict(p,ban=best)),('reverse',dict(p,ban=best+1)),
                   ('delay',dict(p,budget=21+budget)),('ceiling',dict(p,hi=1,budget=14))]:
        yield step,q,xs


def verify_search(history,results):
    for (step,p,base),result in zip(history,results,strict=True):
        xs = result['calls']
        ban = p.get('ban')
        if (result['failures'] or result['hints'] or sum(x!=ban for x in xs)!=p['budget']
                or len(xs)!=p['budget']+int(ban is not None)):
            raise ValueError('wrong valid search budget')
        for x,event in zip(xs,result['events'],strict=True):
            phase,status,args,nodes,scores = event
            expected = observed(p,[],[(phase,x)],[],None)['events'][0]
            expected[1] = 'gave_up' if x==ban else 'passed'
            if (phase not in ('generate','target') or not 0<=x<=p['hi']
                    or difference(expected+[{'target:reading':float(x)}],event)):
                raise ValueError(('wrong target observation',event))
        phases = [e[0] for e in result['events']]
        if step=='plain':
            if xs!=base or set(phases)!={'generate'}:
                raise ValueError('target phase was disabled')
            continue
        warm = max(10,p['budget']//2)+int(step=='displace')
        if step=='ceiling':
            if (max(xs[:10])!=1 or xs[10:12]!=[1,0] or
                    phases!=['generate']*10+['target']*2+['generate']*2):
                raise ValueError('expected a downward probe at the upper bound')
            continue
        common = min(warm,len(base))
        if xs[:common]!=base[:common] or phases[:warm]!=['generate']*warm:
            raise ValueError('wrong warm-up prefix')
        winner = max(x for x in xs[:warm] if x!=ban)
        if step=='delay' and winner==p['hi']-1:
            if xs[warm:warm+5]!=[winner,p['hi'],winner,p['hi'],winner] or phases[warm:warm+6]!=['target']*5+['generate']:
                raise ValueError('unexpected probes after reaching the upper bound')
            continue
        third = winner-1 if step=='reverse' else winner+3
        if xs[warm:warm+3]!=[winner,winner+1,third] or phases[warm:warm+3]!=['target']*3:
            raise ValueError(('optimizer direction',step,xs,warm))
        if step=='reverse' and phases[-1]!='generate':
            raise ValueError('no return to generation')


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
        if law in (pool,search):
            (verify_pool if law==pool else verify_search)(history,oracle)
        for (name,p,expected),a,b in zip(history,oracle,actual,strict=True):
            diff = None if law in (pool,search) else difference(expected,a)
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
                if b['failures'] and b['failures'][0][0]=='AttributeError':
                    group['errors'] = group.get('errors',0)+1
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
    parser.add_argument('law',choices=['database','origins','pool','search'])
    parser.add_argument('--seed',type=int)
    parser.add_argument('--subset')
    args = parser.parse_args()
    seed = args.seed
    if seed is None:
        seed = 1531101 if args.law in ('pool','search') else 1530101
    print(json.dumps(run(globals()[args.law],seed,args.subset),indent=2))
