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


def interior(k,seed,budget,law):
    # Select the intended path from plain generation alone. No target
    # observations or worker results participate in this precondition.
    def prefix(lo,hi,count):
        raw = ref.record(dict(kind='integer',lo=lo,hi=hi),seed,budget=count)
        return [e['draws'][0]-lo for e in raw['trace']]
    hi = 1000000+k-2
    xs = prefix(0,hi,13)
    best = max(xs[:10])
    if law==suffix:
        return 0<best<=hi-6 and ((budget-1)%4!=0 or prefix(0,k+7,12)[11]<k+7)
    if law==competition:
        return xs[0]==0 and 2<best<=hi-15 and not {1,best-1,best-2}.intersection(xs[:10])
    if not 0<best<=hi-3 or xs[:11].count(best)!=1:
        return False
    if law==search:
        displaced = max(x for x in xs[:11] if x!=best)
        warm = prefix(0,hi,(21+budget)//2)
        return (0<displaced<=hi-3 and max(warm)!=hi and
                max(prefix(0,1,10))==1)
    origin = 2**(200+(k-2)%257)
    warm = prefix(origin,origin+2**127-1,11)
    return (warm.count(0)==1 and 1 not in warm and warm[1]<2**127-1
            and max(warm[:10])<2**127-1 and max(warm[1:])<2**max(warm[:10]).bit_length())


def examples(seed,law=None):
    rows = []
    def draw(tc):
        k = tc.draw(ref.g.integers(2,4095))
        inner = tc.draw(ref.g.integers(0,2**31-1))
        budget = tc.draw(ref.g.integers(1,20))
        if law in (search,scores,competition,suffix):
            tc.assume(interior(k,inner,budget,law))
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


def restoration(k,seed,budget):
    """Borrow by ID, keep intervening additions and restore only rejected entries."""
    from mixed_campaign import payload
    from pair_replay import body
    from wide_replay import envelope
    n,decision = 2+(k-2)%5,2+(budget-1)%2
    base = dict(restoration='raise',count=n,decision=decision,hi=k+8,
                seed=seed,budget=1,phases=['generate'])
    recorded = execute([[('record',base,None)]],'-I')[0][0]
    blob, = recorded['hints']
    values = [node['value'] for node in recorded['events'][0][2]]
    if payload(blob)!=body(values) or values[:n]!=list(range(n)) or values[n+1]!=n:
        raise ValueError('wrong fresh IDs or encoding')
    if len(values)!=2*n+decision+4:
        raise ValueError('wrong consumption')
    def predict(p,tape,generate=False):
        labels = dict(zip(tape[:n],range(n)))
        active = set(labels)
        row = dict(seen=[])
        source = iter(tape[n:])
        def choose():
            raw = next(source)
            if generate and raw not in active:
                raise ValueError('generated a missing ID')
            return max((v for v in active if v<=raw),default=min(active))
        failed = False
        if len(labels)==n:
            for i in range(decision):
                selected = choose()
                active.remove(selected)
                row['seen'].append([labels[selected],len(labels)])
                if i==0:
                    new = next(source)
                    labels[new] = n
                    active.add(new)
                    if tape[n+2]>max(labels)+1:
                        break
                    row['peek'] = labels[choose()]
            else:
                if p['restoration']!='reject':
                    row['taken'] = labels[selected] if p['restoration']=='accept' else None
                    active = set(labels)
                    if row['taken'] is not None:
                        active.remove(selected)
                    row['size'] = len(active)
                    row['drain'] = []
                    while active:
                        item = choose()
                        row['drain'].append(labels[item])
                        active.remove(item)
                    tail = next(source,None)
                    if tail is not None:
                        row['tail'] = tail
                        failed = not p.get('repair')
        error = ['ValueError',[str(row['tail'])]] if failed else ['DidNotReproduce',[]]
        if not generate:
            return dict(calls=[row]*(1 if failed else 4),events=[],hints=[],failures=[error])
        bounds = list(range(1,n+1))+[n]+[n+1]*(len(tape)-n-2)+[p['hi']]
        nodes = [dict(type='integer',value=x,was_forced=False,
                      constraints=dict(min_value=0,max_value=hi,shrink_towards=0,weights=None))
                 for x,hi in zip(tape,bounds,strict=True)]
        return dict(calls=[row]*6,events=[[phase,'failed',nodes] for phase in ('generate',None)],
                    hints=[blob],failures=[error])

    yield 'record',base,predict(base,values,True)
    for mode in ('raise','accept','reject','repair'):
        p = dict(base,blob=blob,restoration='raise' if mode=='repair' else mode,repair=mode=='repair')
        yield mode,p,predict(p,values)
    hole = values.copy()
    hole[n] = hole[n+2] = hole[n+3] = 1
    for name,tape in [('predecessor',hole),('swap',[1,0]+hole[2:]),('duplicate',[0,0]+hole[2:]),
                      ('outside',hole[:n+2]+[n+2]+hole[n+3:]),('short',hole[:-1])]:
        p = dict(base,blob=envelope(body(tape)))
        yield name,p,predict(p,tape)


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


def competition(k,seed,budget):
    hi = 1000000+k-2
    warm = [e['draws'][0] for e in ref.record(
        dict(kind='integer',lo=0,hi=hi),seed,budget=10)['trace']]
    m = max(warm)
    if warm[0]!=0 or {1,m-1,m-2}.intersection(warm) or not 2<m<=hi-15:
        raise ValueError('need a clear lower neighbour and room above the leader')
    # Canonically equivalent strings remain distinct. Register the later
    # label first so declaration order and lexical order disagree.
    a,b = 'e\u0301','é'
    goals = [[b,m+1],[a,m]]
    p = dict(lo=0,hi=hi,seed=seed,goals=goals,phases=['generate','target'])
    transfer = [m,m+1,m-1,m+1,m+2,m]
    repeat = [m,m+1,m-1]*2
    exchange = [m,m+1,m+3,m,m,m+1]
    rising = [m+i*(i+1)//2 for i in range(6)]
    high = [[a,hi],[b,0]]
    low = [[a,0],[b,hi]]
    n = 13+budget%4
    for name,path,edits in [
        ('transfer',transfer,{}),
        ('down',[m,m+1,m-1,m-1,m,m-2],dict(goals=[[b,m-1],[a,m]])),
        ('declaration',transfer,dict(goals=goals[::-1])),
        ('exchange',exchange,dict(goals=[[b,m],[a,m+1]])),
        ('omit',repeat,dict(omit=[b,m+1])),
        ('reject',repeat,dict(ban=m+1)),
        ('hit',transfer[:5],dict(fail_at=m+2)),
        ('miss',exchange,dict(goals=[[b,m],[a,m+1]],fail_at=m+2)),
        ('floor',[0,1]+rising[:n-12],dict(goals=low)),
        ('refund',[0,1]+rising[:n-11],dict(goals=low,ban=1)),
        ('starve',rising[:n-10],dict(goals=high)),
        ('short',[m,m+1,m-1,0],dict(goals=high,ban=m+1,fail_at=1)),
        ('handoff',[m,m+1,m-1,0,1],dict(goals=high,ban=m+1,fail_at=1)),
    ]:
        xs = warm+path
        ban = edits.get('ban')
        hit = xs[-1]==edits.get('fail_at')
        q = dict(p,budget=16 if name=='hit' else sum(x!=ban for x in xs),**edits)
        visits = [('generate',x) for x in warm]+[('target',x) for x in path]
        r = observed(q,xs+xs[-1:]*5*hit,visits,xs[-1:]*hit,lambda x:'ValueError')
        for event in r['events']:
            x = event[2]['x_1']
            event[1] = 'gave_up' if x==ban else 'failed' if x==q.get('fail_at') else 'passed'
            event.append({'target:'+label:float(min(x-center,center-x))
                          for label,center in q['goals'] if [label,x]!=q.get('omit')})
        yield name,q,r
        if hit:
            for variant,targets,fail in [('single',high[:1],True),('plain',[],True),
                                         ('repair',goals,False),('plain-repair',[],False)]:
                value = xs[-1]
                replay = dict(q,blob=r['hints'][0],goals=targets,fail_at=value+int(not fail))
                error = ['ValueError',[str(value)]] if fail else ['DidNotReproduce',[]]
                yield name+'-'+variant,replay,dict(calls=[value]*(1 if fail else 4),
                                                   events=[],hints=[],failures=[error])
    collision = dict(p,budget=n,goals=[[b,m],[b,m+1]])
    message = (f'tc.target({-m-1}, label="é") would overwrite previous tc.target(_, label="é"); '
               'each label can be observed at most once per test case')
    yield 'collision',collision,dict(calls=[0],events=[],hints=[],failures=[['InvalidArgument',[message]]])


def cadence(k,seed,budget):
    hi = 2**52
    center = 1234567890123456+k-2
    large = 1600+8*budget
    p = dict(lo=0,hi=hi,seed=seed,goals=[['distance',center]],phases=['generate','target'])
    raw = ref.record(dict(kind='integer',lo=0,hi=hi),seed,budget=large)
    stream = [e['draws'][0] for e in raw['trace']]
    for name,n in [('single',999),('split',1000),('tail',1001),('quarter',large)]:
        yield name,dict(p,budget=n),stream
    # A single extra valid case in the first slice can expose a failure.
    leader = min(stream[:200],key=lambda x:abs(x-center))
    value = climb(leader,center,201)[-1]
    for name,n in [('cut',1607),('reach',1608)]:
        yield name,dict(p,budget=n,fail_at=value),stream
    for name,fail in [('replay',value),('repair',value+1)]:
        yield name,dict(p,budget=1608,goals=[],blob=canonical((value,)),fail_at=fail),[value]


def climb(start,center,count):
    # Every committed step improves strictly here. Double after five,
    # then bisect around the maximum admitted step without a callback
    # for out-of-range proposals. Restart from the best after each sweep.
    limit = 2**20
    steps = [1,2,3,4,5]
    while 2*steps[-1]<=limit:
        steps.append(2*steps[-1])
    low,high = steps[-1],2*steps[-1]
    while high-low>1:
        mid = (low+high)//2
        if mid>limit:
            high = mid
        else:
            low = mid
            steps.append(mid)
    sign = 1 if center>start else -1
    if abs(center-start)<=limit*count:
        raise ValueError(('insufficient runway',center,start))
    probes = []
    while len(probes)<count:
        probes.append(start)
        if sign<0:
            probes.append(start+1)
        for step in steps:
            start += sign*step
            probes.append(start)
        if sign>0:
            probes.append(start-1)
    return probes[:count]


def verify_cadence(history,results):
    for (name,p,stream),r in zip(history,results,strict=True):
        if 'blob' in p:
            hit = name=='replay'
            error = ['ValueError',[str(stream[0])]] if hit else ['DidNotReproduce',[]]
            if difference(dict(calls=stream*(1 if hit else 4),events=[],hints=[],failures=[error]),r):
                raise ValueError((name,'wrong replay'))
            continue
        n = p['budget']
        center = p['goals'][0][1]
        warm = n//2 if n<1000 else 200
        leader = min(stream[:warm],key=lambda x:abs(x-center))
        expected = [('generate',x) for x in stream[:warm]]
        remaining = n-warm if n<1000 else n//2
        while len(expected)<n:
            cap = remaining if n<1000 else min(remaining,max(200,remaining//4))
            count = min(n-len(expected),cap)
            if count:
                path = climb(leader,center,count)
                expected.extend(('target',x) for x in path)
                leader = min(path,key=lambda x:abs(x-center))
                remaining -= count
            # Earlier generation can restart a pass only on a strict record.
            for _ in range(count if remaining else n):
                if len(expected)==n:
                    break
                x = stream[len(expected)]
                expected.append(('generate',x))
                if remaining and abs(x-center)<abs(leader-center):
                    leader = x
                    break
        xs = [x for _,x in expected]
        failures,hints = [],[]
        if name=='reach':
            value = p['fail_at']
            if xs.index(value)!=400 or expected[400][0]!='target':
                raise ValueError('missed first slice boundary')
            xs = xs[:401]+[value]*5
            expected = expected[:401]+[(None,value)]
            failures = [['ValueError',[str(value)]]]
            hints = [canonical((value,))]
        elif p.get('fail_at') in xs:
            raise ValueError('cut case unexpectedly reachable')
        if r['failures']!=failures or r['hints']!=hints or r['calls']!=xs:
            raise ValueError((name,'callback sequence',difference(xs,r['calls']),r['failures']))
        for i,((phase,x),e) in enumerate(zip(expected,r['events'],strict=True)):
            event = observed(p,[],[(phase,x)],[],None)['events'][0]
            event[1] = 'failed' if x==p.get('fail_at') else 'passed'
            event.append({'target:distance':float(min(center-x,x-center))})
            if event!=e:
                raise ValueError((name,i,event,e))


def cadence_witness(r):
    from itertools import groupby
    phases = []
    for phase,group in groupby(r['events'],lambda e:e[0]):
        values = [e[2]['x_1'] for e in group]
        phases.append([phase,len(values),values[0],values[-1]])
    return dict(calls=len(r['calls']),phases=phases,failures=r['failures'],hints=r['hints'])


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


def edits(k,seed,budget):
    """Edit a generator after shrinking and replay both tapes on identical inputs."""
    import base64
    from pair_replay import body
    from itertools import product
    import unicodedata

    def raw(payload):
        return base64.b64encode(b'\0'+payload).decode()

    def attempt(p,blob,draws,failed):
        expected = dict(calls=[draws]*(1 if failed else 4),events=[],hints=[],
                        failures=[['ValueError',[str(tuple(x)) if isinstance(x,list) else str(x) for x in draws]]] if failed
                                  else [['DidNotReproduce',[]]])
        return dict(p,blob=blob,phases=['generate']),expected

    sample = dict(items=[0,k,k],trigger=k,seed=0,budget=2+budget)
    tree = dict(width=2+seed%3,leaf=k,trigger=True,seed=4,budget=1)
    for shape,p in [('sample',sample),('tree',tree)]:
        for stage,shrink in [('raw',False),('small',True)]:
            phases = ['generate','shrink'] if shrink else ['generate']
            if shape=='sample':
                blob = raw(body([1 if shrink else 2]))
                final = [k]
            else:
                tape = [0,0,1] if shrink else [1,0,0,0,0,1]
                blob = raw(len(tape).to_bytes(4,'little')+b''.join(bytes([1,x]) for x in tape))
                final = [k,True]
            yield f'{shape}-{stage}',dict(p,phases=phases),dict(blob=blob,final=final)
            yield f'{shape}-{stage}-same',*attempt(p,blob,final,True)
            if shape=='sample':
                edit = dict(p,items=[0,k,k+1])
                changed = [k if shrink else k+1]
                flip = k+1
                cut = dict(p,items=[0,k])
                yield f'sample-{stage}-cut',*attempt(cut,blob,[k] if shrink else [],shrink)
            else:
                edit = dict(p,width=1)
                changed = final if shrink else [[k],False]
                flip = False
            yield f'{shape}-{stage}-edit',*attempt(edit,blob,changed,shrink)
            yield f'{shape}-{stage}-flip',*attempt(dict(edit,trigger=flip),blob,changed,not shrink)

    letter = 'eioua'[(k-2)%5]
    accent = chr(0x301)
    shortest = letter+accent
    composed = unicodedata.normalize('NFC',shortest)
    alphabet = composed+accent+letter
    def decomposed(s):
        return unicodedata.normalize('NFC',s)!=s
    if [s for n in range(3) for chars in product(alphabet,repeat=n)
            if decomposed(s:=''.join(chars))]!=[shortest]:
        raise ValueError('expected exactly one shortest counterexample')
    opts = dict(min_codepoint=767,max_codepoint=769,categories=['M'],
                exclude_characters=chr(768),include_characters=letter+composed)
    text = dict(options=opts,composed=composed,maximum=3,trigger=True,
                seed=0,budget=1+budget,phases=['generate','shrink'])
    explicit = dict(text,options=dict(alphabet=alphabet))
    blob = raw(bytes([1,0,0,0,4,2,0,0,0])+shortest.encode('utf-32le'))
    for step,q in [('category',text),('alphabet',explicit)]:
        yield step,q,dict(blob=blob,final=[shortest])
    replay = dict(explicit,maximum=2)
    yield 'text-same',*attempt(replay,blob,[shortest],True)
    yield 'text-repair',*attempt(dict(replay,trigger=False),blob,[shortest],False)
    yield 'text-length',*attempt(dict(replay,maximum=1),blob,[],False)
    yield 'text-exclude',*attempt(dict(replay,options=dict(alphabet=letter+composed)),blob,[],False)


def verify_edits(history,results):
    for (step,p,expected),r in zip(history,results,strict=True):
        if 'blob' in p:
            diff = difference(expected,r)
            if diff:
                raise ValueError((step,p,diff))
            continue
        final = expected['final']
        if (r['hints']!=[expected['blob']] or r['calls'][-1]!=final or
                r['failures']!=[['ValueError',[str(x) for x in final]]] or
                r['events'][-1][:2]!=[None,'failed']):
            raise ValueError((step,p,r['hints'],r['calls'][-1]))
        nodes = r['events'][-1][2]
        if step.startswith('sample'):
            x = final[0]
            values = [0]+[x]*6
            if step=='sample-small':
                values += [0,x,x]
            if r['calls']!=[[v] for v in values] or nodes[0]['value']!=(2 if step=='sample-raw' else 1):
                raise ValueError('wrong sample index')
        if step.startswith('tree'):
            completed = [entry for entry in r['calls'] if entry]
            small = step=='tree-small'
            bits = [True]*6+([True,False,False,False,True] if small else [])
            if completed!=[[p['leaf'],bit] for bit in bits] or r['calls'].count([])!=(64 if small else 0):
                raise ValueError('wrong recursive retry count')
            if [i for i,node in enumerate(nodes) if node['was_forced']]!=([] if small else [1,2]):
                raise ValueError('wrong forced branch')
        if step=='category':
            if difference(r,results[history.index((step,p,expected))+1]):
                raise ValueError('explicit and category alphabets differ')


def visibility(k,**_):
    phases = ['explicit','generate','shrink']
    base = dict(lo=0,hi=1,explicit=k,phases=phases,seed=0,budget=1,stop=False,multiple=True)
    for mask in range(8):
        visible = [s for i,s in enumerate(phases) if mask & (1<<i)]
        p = dict(base,visible=visible)
        visits = [(s,x) for s,x in [('generate',1),('shrink',0)] if s in visible]
        same = observed(p,[k]+[1]*6+[0,0],visits,[0],lambda x:'ValueError')
        same['failures'] = [['ValueError',[str(k)]]]
        yield 'visible-'+('-'.join(visible) or 'none'),p,same
    split = dict(same,failures=[['IndexError',[str(k)]],['ValueError',['0']]])
    yield 'split',dict(base,split=True),split
    yield 'only',dict(base,multiple=False),dict(calls=[k],events=[],hints=[],failures=same['failures'])
    yield 'hint',dict(base,recording=0),dict(calls=[0],events=[],hints=[],failures=[['ValueError',['0']]])


def persistence(k,**_):
    # Both positive integers occupy two bytes. Their little-endian order
    # reverses across a carry, unlike numerical failure reporting order.
    pivot = (1+(k-2)%100)*256
    for label,lo,stop in [('carry',pivot-1,True),('next',pivot,True),('continue',pivot-1,False)]:
        hi = lo+1
        first,second = sorted([lo,hi],key=lambda x:x.to_bytes(2,'little'))
        def failure(x):
            return 'ValueError' if x==lo else 'IndexError'
        store = dict(lo=lo,hi=hi,seed=3,budget=1,key=label,stop=False,phases=['generate','shrink'])
        yield label+'-store',store,observed(store,[lo]*6+[hi,hi,lo],
                                            [('generate',lo),('shrink',hi)],[lo],failure)
        base = dict(store,phases=['reuse'],multiple=True,stop=True)
        for name,p,probes,finals in [
            ('reveal',base,[first,second],[hi,lo]),
            ('narrow',dict(base,multiple=False,stop=stop),[first] if stop else [first,second],
             [first] if stop else [lo]),
            ('restore',base,[first] if stop else [first,second],[first] if stop else [hi,lo]),
            ('revive',dict(base,allow=[first]),[first,second],[second]),
            ('clear',dict(base,allow=[first,second]),[second],[]),
            ('empty',base,[],[]),
        ]:
            confirm = [hi,lo] if name=='narrow' and not stop else finals
            r = observed(p,probes+confirm,[('reuse',x) for x in probes],finals,failure)
            for event in r['events']:
                if event[2]['x_1'] in p.get('allow',[]):
                    event[1]='passed'
            yield label+'-'+name,p,r


def masking(k,seed,budget):
    """A feature key can hide a target without clearing its reservation."""
    from pair_replay import body
    from wide_replay import envelope
    p = dict(lo=0,hi=k+98,seed=seed,budget=2+budget%4,phases=['generate'])
    raw = ref.record(dict(kind='integer',lo=0,hi=p['hi']),seed,budget=p['budget'])
    xs = [e['draws'][0] for e in raw['trace']]
    if xs[0]!=0 or not xs[1]:
        raise ValueError('need a distinct second draw')
    x = xs[1]
    blob = envelope(b'\x02\0\0\0'+body([x])[4:]+b'\x05\0\0\0\0')
    for label in ('','é' if k%2 else 'x'):
        key = 'target:'+label if label else 'target'
        stem = 'named' if label else 'default'
        for mode in ('bare','before','after','text','reset','pass'):
            q = dict(p,masking=mode,label=label)
            visits = xs if mode=='pass' else xs[:2]
            finals = [] if mode=='pass' else [x]
            result = observed(q,visits+finals*5,[('generate',v) for v in visits],finals,lambda v:'ValueError')
            result['hints'] = [blob] if finals else []
            for event in result['events']:
                v = event[2]['x_1']
                event[1] = 'passed' if not finals else ('gave_up' if v==0 else 'failed')
                event[3].append(dict(type='clone',value=[],constraints=dict(spans=[]),was_forced=False))
                score = float(v) if v else 1e10
                if mode=='text':
                    score = ''
                elif mode!='bare' and (mode!='reset' or not v):
                    score = -7.
                event.append({key:score,'duplicate':''})
            yield stem+'-'+mode,q,result
        for repair in (False,True):
            q = dict(p,masking='after',label=label,blob=blob,miss=repair)
            error = ['DidNotReproduce',[]] if repair else ['ValueError',[str(x)]]
            yield stem+('-repair' if repair else '-replay'),q,dict(
                calls=[x]*(4 if repair else 1),events=[],hints=[],failures=[error])


def reservations(k,seed,budget):
    """Score registration is atomic across clones and local to a replay attempt."""
    depth = 1 + k % 3
    flags, hints = [], []
    def record(tc):
        branch = tc
        for _ in range(depth):
            branch = branch.clone()
        flag = tc.draw(ref.g.booleans())
        flags.append(flag)
        raise ValueError(flag)
    try:
        ref.h.run(record,seed=seed,test_cases=1,database=None,phases=[ref.h.Phase.generate],
                  reproducer=lambda b:hints.append(b) or 'recorded')
    except ValueError:
        if len(hints)!=1 or len(flags)!=6 or len(set(flags))!=1:
            raise ValueError('missing stable clone recording')
    label = ('','é','label"','行\n')[k%4]
    quoted = json.dumps(label,ensure_ascii=False)
    for direction in ('parent','child'):
        for invalid,word in [('nan','NaN'),('inf','inf'),('-inf','-inf')]:
            finite = f'tc.target({word}, label={quoted}) requires a finite score; got non-finite value'
            duplicate = (f'tc.target({-k}, label={quoted}) would overwrite previous '
                         f'tc.target(_, label={quoted}); each label can be observed at most once per test case')
            steps = [[0,invalid,label],[1,k,label],[0,invalid,label],[0,-k,label],
                     [1,-k,label],[0,k,'e\u0301']]
            trace = [finite,None,finite,duplicate,duplicate,None,flags[0]]
            for change in (False,True):
                p = dict(seed=seed,budget=budget,phases=['generate'],blob=hints[0],
                         reservations=steps,levels=depth,reverse=direction=='child',
                         fail_flag=flags[0]!=change)
                failure = ['DidNotReproduce',[]] if change else ['ValueError',[str(flags[0])]]
                name = direction+'-'+invalid.replace('-inf','negative-inf')+('-repair' if change else '')
                yield name,p,dict(calls=[trace]*(4 if change else 1),events=[],hints=[],failures=[failure])


def rounding(k,**_):
    import base64
    import struct
    for label,delta in [('down',0),('up',2)]:
        lo = 2**24+4*(k-2)+delta
        p = dict(lo=lo,hi=lo+16,precision=64,seed=0,budget=12,fail_at=lo+1,
                 phases=['generate','target'])
        blob = base64.b64encode(bytes([0,1,0,0,0,2])+struct.pack('<d',lo+1)).decode()
        for width in [32,64]:
            q = dict(p,precision=width)
            for name,r in [('plain',dict(q,phases=['generate'])),('short',dict(q,budget=11)),('probe',q)]:
                yield f'{label}-{width}-{name}',r,blob
        for name,width,threshold in [('exact',64,lo+1),('miss',32,lo+1),('rounded',32,lo+delta)]:
            yield label+'-'+name,dict(p,blob=blob,precision=width,fail_at=threshold),blob


def verify_rounding(history,results):
    import struct
    for (step,p,blob),r in zip(history,results,strict=True):
        a = p['lo']
        w = p['precision']
        target = float(a+1)
        rounded = float(a+a%4) if w==32 else target
        if 'blob' in p:
            failed = rounded==p['fail_at']
            exp = dict(calls=[rounded]*(1 if failed else 4),events=[],hints=[],
                       failures=[['ValueError',[str(rounded)]]] if failed else [['DidNotReproduce',[]]])
            if difference(exp,r):
                raise ValueError((step,difference(exp,r)))
            continue
        fail = step.endswith('64-probe')
        if (r['hints']!=([blob] if fail else []) or
                r['failures']!=([['ValueError',[str(target)]]] if fail else [])):
            raise ValueError((step,r['failures']))
        phases = ['generate']*10
        phases += ['generate' if step.endswith('plain') else 'target']*(p['budget']-10)
        if fail:
            phases.append(None)
        if [e[0] for e in r['events']]!=phases:
            raise ValueError('unexpected target phases')
        for phase,status,args,nodes,scores in r['events']:
            node, = nodes
            raw = node['value']
            delivered = struct.unpack('<f',struct.pack('<f',raw))[0] if w==32 else raw
            if (args!={'x_1':delivered} or scores!={'target:gap':a-delivered} or
                    status!=('failed' if delivered==target else 'passed')):
                raise ValueError('score or predicate used the wrong precision')
        calls = [e[2]['x_1'] for e in r['events'][:p['budget']]]
        if fail:
            calls += [target]*5
        if r['calls']!=calls:
            raise ValueError('wrong confirmation count')
        if step.endswith('probe'):
            if calls[10:12]!=[a,rounded] or r['events'][11][3][0]['value']!=target:
                raise ValueError('unit increment not reached')


def accounting(k,**_):
    seed = [0,1,4][(k-2)%3]
    scale = 2*(1+(k-2)%499)
    base = dict(seed=seed,scale=scale,explicit=k+1,lo=0,hi=1,budget=1,phases=['explicit','generate'])
    for mode in ['ordinary','early','reverse','collision','hidden']:
        p = dict(base,visible=[] if mode=='hidden' else ['generate'])
        p[mode] = True
        rejected = {0:1,1:3,4:5}[seed]
        xs = [1]*rejected+[0]
        visits = [] if mode=='hidden' else [('generate',x) for x in xs]
        r = observed(p,[k+1]+xs,visits,[],None)
        for e in r['events']:
            x = e[2]['x_1']
            e[1] = 'gave_up' if x else 'passed'
            last = float(x if mode=='reverse' else x+scale)
            features = {'visit':'','branch'+str(x):'','reading':'' if mode=='collision' else last}
            if not x:
                features['accepted']=''
            e.append({} if x and mode=='early' else features)
        labels = ['accepted','branch0']+(['reading'] if mode=='collision' else [])+['visit']
        r['events'].append(['Hegel Statistics',[
            'Statistics (over 1 test cases):',
            *[f'* {label}: 100.0% of test cases' for label in labels],
            f'* reading: count 2, min 0, median {scale//2}, mean {scale/2:.2f}, p90 {scale}, max {scale}',
            f'- 1 passing, 0 failing, and {rejected} invalid test cases',
            '- Stopped because settings.test_cases=1']])
        yield mode,p,r


def health(k,**_):
    seed = [0,1,4][(k-2)%3]
    checks = ['large_initial_test_case','test_cases_too_large','filter_too_much']
    p = dict(seed=seed,depth=0,label=k,budget=2,phases=['generate'],suppress=[])
    for n,name in enumerate(['initial','large','filter','exhaust']):
        yield name,dict(p,suppress=checks[:n]),None
    yield 'one',dict(p,budget=1),None
    yield 'unbounded',dict(p,suppress=checks[:1],unbounded=True),None
    yield 'at',dict(p,depth=1000),None
    yield 'beyond',dict(p,depth=1001),None


def verify_health(history,results):
    for (name,p,_),r in zip(history,results,strict=True):
        calls = r['calls']
        for bit,(phase,status,code,nodes) in zip(calls,r['events'],strict=True):
            expected = 1 if bit or name=='beyond' else 2 if name=='at' else 0
            if (phase!='generate' or code!=expected or status!=('passed' if code==2 else 'gave_up')
                    or len(nodes)!=1 or nodes[0]['value'] is not bit):
                raise ValueError((name,'wrong abandonment kind'))
        if name=='at':
            ok = calls.count(False)==2 and not calls[-1] and not r['failures']
        elif name=='exhaust':
            ok = len(calls)==459 and r['failures']==[['Unsatisfiable',[]]]
        else:
            if name=='initial':
                check,stop = 'large_initial_test_case',calls==[False]
            elif name in ('large','one','unbounded'):
                check,stop = 'test_cases_too_large',calls.count(False)==20 and not calls[-1]
            else:
                check = 'filter_too_much'
                stop = len(calls)==50 if name=='beyond' else sum(calls)==50 and calls[-1]
            ok = stop and r['failures']==[['FailedHealthCheck',[check]]]
        if not ok or r['hints']:
            raise ValueError((name,len(calls),r['failures']))
    if results[1]!=results[5]:
        raise ValueError('choice limit changed stack guard')


def repeat(k,budget,**_):
    p = dict(seed=0,budget=max(4,budget),charge=k,limit=k+2,phases=['generate'])
    yield 'raw',p,None
    yield 'shrink',dict(p,phases=['generate','shrink']),None
    for name,change in [('same',{}),('admit',dict(admit=True)),('late',dict(late=True)),('higher',dict(limit=k+3))]:
        yield name,dict(p,blob='AXicY2MAAi5GEMnIiMZgYmQAAANLAC8=',**change),None


def verify_repeat(history,results):
    for (name,p,_),r in zip(history,results,strict=True):
        failed = name not in ('late','higher')
        expected = [['ValueError',[str(2+p['charge'])]]] if failed else [['DidNotReproduce',[]]]
        if r['failures']!=expected:
            raise ValueError((name,'state',r['failures']))
        for attempted,admitted in r['calls']:
            if admitted!=[x for x in attempted if x or name=='admit']:
                raise ValueError((name,'assumption'))
        if 'blob' in p:
            if ([xs for xs,_ in r['calls']]!=[[0,2]]*(1 if failed else 4) or r['events'] or r['hints']):
                raise ValueError((name,'replay'))
        else:
            final = [0,2] if name=='shrink' else [0,0,2]
            if [xs for xs,_ in r['calls'][:2]]!=[[],[0,0,2]] or r['calls'][-1][0]!=final:
                raise ValueError((name,'essential rejected step'))
            nodes = r['events'][-1][2]
            steps = [n['value'] for n in nodes if n['type']=='integer' and n['constraints']['max_value']==3]
            if steps!=final or r['events'][-1][:2]!=[None,'failed']:
                raise ValueError((name,'final nodes'))
    if results[1]['hints']!=[history[2][1]['blob']] or results[0]['hints']==results[1]['hints']:
        raise ValueError('wrong shrink recording')


def projections(k,seed,budget):
    from pair_replay import body
    from wide_replay import envelope
    base = (k-2)*(-1 if seed%2 else 1)
    u = seed%4
    v = u^2
    # Each rejected candidate shares one key with u. Neither can reserve
    # the other key. The last candidate needs both uncommitted keys.
    quad = [u,v,u^1,u^3]
    pair = [2,0,0,1,1]
    def unique(mode):
        stop = {'ab':4,'ba':4,'joint':2,'a':2,'b':3}[mode]
        keys = [mode] if mode=='joint' else list(mode)
        trace = [[key,x+base] for x in quad[:stop] for key in keys]
        return trace+[['list',[u+base,quad[stop-1]+base]]]
    def mapping(duplicate):
        probes = [['key',2+base],['value',base]]
        if duplicate:
            probes.append(['key',base])
        return probes+[['key',1+base],['value',1+base],['dict',[[0,base],[1,1+base]]]]
    def case(name,chain,xs,trace,suffix,match=True):
        failed = match and suffix is not None
        if suffix is not None:
            trace = trace+[['suffix',base+suffix]]
        target = suffix if suffix is not None else 2
        if not match:
            target = 3-target if chain==['dict'] else target^1
        p = dict(seed=seed,budget=budget,phases=['generate'],chain=chain,base=base,
                 blob=envelope(body([base+x for x in xs]),compressed=not seed%2),fail_at=base+target)
        failure = ['ValueError',[str(base+target)]] if failed else ['DidNotReproduce',[]]
        return name,p,dict(calls=[trace]*(1 if failed else 4),events=[],hints=[],failures=[failure])
    for mode,last in [('ab',u),('ba',u),('joint',u^1),('a',u^1),('b',u^3)]:
        yield case(mode,[mode],quad+[u],unique(mode),last)
    reduced = unique('ab')
    del reduced[4:6]
    yield case('minimal',['ab'],[u,v,u^3,u^1],reduced,u^1)
    yield case('repair',['ab'],quad+[u],unique('ab'),u,False)
    yield case('short',['ab'],quad,unique('ab'),None)
    for name,xs,dup,last in [('duplicate',pair+[2],True,2),('edit',[2,0,1,1,1,2],False,1),
                             ('delete',[2,0,1,1,2],False,2),('cut',pair,True,None),
                             ('edit-cut',[2,0,1,1,1],False,1)]:
        yield case(name,['dict'],xs,mapping(dup),last)
        if name in ('duplicate','edit'):
            yield case(name+'-flip',['dict'],xs,mapping(dup),last,False)
    yield case('list-first',['ab','dict'],quad+pair+[2],unique('ab')+mapping(True),2)
    yield case('dict-first',['dict','ba'],pair+quad+[u],mapping(True)+unique('ba'),u)


def iterator(k,budget,**_):
    p = dict(seed=0,budget=max(5,budget),marker=k+97,stream=True,
             remaining=1,minimum=1,phases=['generate','shrink'])
    yield 'shrink',p,None
    for name,change in [('same',{}),('immutable',dict(mutate=False)),('higher',dict(minimum=2)),
                        ('list',dict(stream=False)),('restart',dict(stream=False,remaining=2))]:
        yield name,dict(p,recording=0,**change),None


def verify_iterator(history,results):
    for (name,p,_),r in zip(history,results,strict=True):
        def entry(a,b,suffix):
            before = [[a],[b]]
            first = [a,p['marker']] if p.get('mutate',True) else [a]
            after = [first,[b]]
            if p['stream']:
                return [f'iter({before})',f'iter({after})',first,[[b]],[],suffix]
            return [str(before),str(after),first,after,after,suffix]
        fail = name not in ('higher','list')
        expected = [['ValueError',['1']]] if fail else [['DidNotReproduce',[]]]
        if r['failures']!=expected:
            raise ValueError((name,'failure',r['failures']))
        if name=='shrink':
            if (r['calls'][:2]!=[entry(0,0,0),entry(4,1,1)] or r['calls'][-1]!=entry(0,0,1)
                    or r['hints']!=[canonical((0,0,1))]):
                raise ValueError('wrong iterator minimum')
            interruptions = 0
            for phase,status,args,nodes in r['events']:
                if (phase,status,args,len(nodes))==('shrink','gave_up',{},1):
                    interruptions += 1
                    continue
                a,b,suffix = [n['value'] for n in nodes]
                if args!={'stream_1':entry(a,b,suffix)[0],'suffix_1':suffix}:
                    raise ValueError('observation lost the initial snapshot')
            if interruptions!=3 or r['events'][-1][:2]!=[None,'failed']:
                raise ValueError('missing iterator final')
        elif r['calls']!=[entry(0,0,1)]*(1 if fail else 4) or r['hints'] or r['events']:
            raise ValueError((name,'iterator versus restartable list'))


def omitted(k,seed,budget):
    from wide_replay import envelope
    from pair_replay import body
    m = 2**127
    for name,anchor,delta,cut,converted,reach in [
        ('zero',0,0,2,False,'asymmetric'),('shift',0,1,2,False,'full'),
        ('early',0,0,1,False,'early'),
        ('integer',2**53+4*(k-2),1,2,False,'full'),
        ('down',2**53+4*(k-2),1,2,True,'short'),
        ('exact',2**53+4*(k-2)+1,1,2,True,'full'),
        ('up',2**53+4*(k-2)+2,1,2,True,'empty'),
    ]:
        for side,sign in [('positive',1),('negative',-1)]:
            stage = ('short' if sign>0 else 'full') if reach=='asymmetric' else reach
            parent = [0,1,-1][seed%3]
            tape = [parent,sign*(anchor+1),sign*(anchor+m),2*sign]
            p = dict(seed=seed,budget=budget,phases=['generate'],anchor=anchor,sign=sign,
                     delta=delta-parent,converted=converted,cutoff=cut,blob=envelope(body(tape)))
            trace = [['parent',parent]]
            if stage!='empty':
                trace.append(['test',1])
            if stage=='full':
                trace.extend([['test',m],['child',m],['suffix',2*sign]])
            elif stage=='early':
                trace.extend([['child',1],['suffix',sign*m]])
            complete = stage in ('full','early')
            for variant in (['hit','repair'] if complete else ['interrupt']):
                hit = variant=='hit'
                target = trace[-1][1] if hit else 0
                error = ['ValueError',[str(target)]] if hit else ['DidNotReproduce',[]]
                expected = dict(calls=[trace]*(1 if hit else 4),events=[],hints=[],failures=[error])
                yield f'{name}-{side}-{variant}',dict(p,fail_at=target),expected
                if variant!='repair':
                    bound = anchor+delta
                    if converted:
                        bound += {1:-1,2:0,3:1}[bound%4]
                    far = max(m-1,bound+m-1) if sign>0 else min(-m,1-bound-m)
                    yield f'{name}-{side}-explicit',dict(p,fail_at=target,far=far),expected


def scores(k,seed,budget):
    # Binary64 conversion happens before the optimizer compares scores.
    base = list(search(k,seed,budget))[0]
    xs = base[2][:10]
    winner = max(xs)
    p = dict(seed=seed,lo=0,hi=base[1]['hi'],budget=12,phases=['generate','target'],
             peak=winner,fail_at=winner+1)
    for name,bias,step in [('below',-1,1),('tie',0,1),('double',0,2),('up',2,1)]:
        yield name,dict(p,bias=2**53+bias,increment=step),xs
    for name,delta in [('tied-replay',1),('changed',2)]:
        yield name,dict(p,bias=2**53,increment=1,blob=canonical((winner+1,)),fail_at=winner+delta),xs
    origin = 2**(200+(k-2)%257)
    q = dict(seed=seed,lo=origin,hi=None,budget=12,phases=p['phases'],fail_at=1)
    explicit = dict(kind='integer',lo=origin,hi=origin+2**127-1)
    warm = ref.record(explicit,seed,budget=11)
    offsets = [e['draws'][0]-origin for e in warm['trace']]
    largest = max(offsets[:10])
    width = largest.bit_length()
    flat = 2**(width+53)
    midpoint = flat+2**width-largest
    for name,bias,ban in [('separate',flat//2,None),('flat',flat,None),
                          ('midpoint',midpoint,None),('unit',midpoint+1,None),
                          ('disqualify',flat,0),('overflow',2**1024,None)]:
        yield name,dict(q,bias=bias,ban=ban),offsets
    for name,ban in [('remote-replay',None),('reject',1),('without-score',None),('plain-reject',1)]:
        yield name,dict(q,bias=flat//2,ban=ban,unscored=name in ('without-score','plain-reject'),
                        blob=canonical((origin+1,))),offsets


def verify_scores(history,results):
    for (name,p,base),r in zip(history,results,strict=True):
        peak = p.get('peak')
        ban = p.get('ban')
        def score(x):
            delta = x if peak is None else p['increment']*int(x==peak)
            exact = p['bias']+delta
            quantum = 1 << max(0,exact.bit_length()-53)
            units,remainder = divmod(exact,quantum)
            if 2*remainder>quantum or (2*remainder==quantum and units%2):
                units += 1
            return float(units*quantum)
        if 'blob' in p:
            value = peak+1 if peak is not None else 1
            fail = value==p['fail_at'] and value!=ban
            error = ['ValueError',[str(value)]] if fail else ['DidNotReproduce',[]]
            if difference(dict(calls=[p['lo']+value]*(1 if fail else 4),events=[],hints=[],failures=[error]),r):
                raise ValueError((name,'wrong score replay'))
            continue
        overflow = name=='overflow'
        if overflow:
            xs,phases = [0],['generate']
            error = [['OverflowError',['int too large to convert to float']]]
        else:
            warm = base[:10+int(ban is not None)]
            eligible = [x for x in warm if x!=ban]
            winner = max(eligible,key=score)
            if (winner==0)!=(name in ('tie','flat','midpoint')):
                raise ValueError((name,'wrong tie direction',winner))
            xs = warm+[winner,winner+1]
            phases = ['generate']*len(warm)+['target']*2
            error = [['ValueError',[str(xs[-1])]]] if xs[-1]==p['fail_at'] else []
        calls = [x+p['lo'] for x in xs]
        if error:
            xs.append(xs[-1])
            phases.append(None)
            calls += calls[-1:]*5
        if r['calls']!=calls or r['failures']!=error or r['hints']!=([canonical((calls[-1],))] if error else []):
            raise ValueError((name,'target outcome',r['calls'][-2:],r['failures']))
        for phase,x,event in zip(phases,xs,r['events'],strict=True):
            status = 'gave_up' if x==ban else 'failed' if overflow or x==p['fail_at'] else 'passed'
            raw = p['lo']+x
            hi = p['hi'] if p['hi'] is not None else p['lo']+2**127-1
            node = observed(dict(lo=p['lo'],hi=hi),[],[(phase,raw)],[],None)['events'][0][3]
            features = {} if overflow else {'target:peak':score(x)}
            expected = [phase,status,{'x_1':float(raw) if peak is None else raw},ref.encode(node),features]
            if difference(expected,event):
                raise ValueError((name,difference(expected,event)))


def frontier(k,seed,budget):
    hi = 1000000+k-2
    phases = ['generate','target']
    for name,inner in [('at',12053 if seed%2 else 506),('near',57 if seed%2 and seed!=7 else 7)]:
        base = dict(lo=0,hi=hi,seed=inner,score=1,phases=phases)
        prefix = ref.record(dict(kind='integer',lo=0,hi=hi),inner,budget=10)
        warm = [e['draws'][0] for e in prefix['trace']]
        path = [hi,hi-1] if name=='at' else [hi-1,hi,hi-1,hi,hi-1]
        if max(warm)!=path[0]:
            raise ValueError('wrong warm-up maximum')
        for tail,n in [('probe',2),('finish',len(path)+1+budget%4)]:
            yield name+'-'+tail,dict(base,budget=10+n),(warm,path[:n])
        if name=='near':
            yield 'reject-ceiling',dict(base,budget=16,ban=hi),(warm,[hi-1,hi,hi-2])
    lo = 2**(200+(k-2)%257)
    p = dict(lo=lo,hi=None,bias=2**97,seed=392,phases=phases,budget=12,fail_at=1)
    prefix = ref.record(dict(kind='integer',lo=lo,hi=lo+2**127-1),392,budget=11)
    warm = [e['draws'][0]-lo for e in prefix['trace']]
    if warm.index(1)!=4:
        raise ValueError('missing early failure')
    yield 'preempt',p,(warm[:5],[])
    yield 'move',dict(p,fail_at=2),(warm[:10],[0,1])
    yield 'reject-twice',dict(p,ban=1),(warm,[0,1])


def verify_frontier(history,results):
    for (name,p,(warm,path)),r in zip(history,results,strict=True):
        xs = [x-p['lo'] for x in r['calls']]
        ban = p.get('ban')
        if xs[:len(warm)+len(path)]!=warm+path:
            raise ValueError((name,'search direction'))
        phases = ['generate']*len(warm)+['target']*len(path)
        if name=='preempt':
            if (xs!=warm+[1]*5 or r['hints']!=[canonical((p['lo']+1,))] or
                    r['failures']!=[['ValueError',['1']]]):
                raise ValueError('missed generated failure')
            phases.append(None)
            xs = warm+[1]
        else:
            if (r['failures'] or r['hints'] or len(xs)!=p['budget']+xs.count(ban) or
                    xs.count(ban)!={'reject-ceiling':1,'reject-twice':2}.get(name,0)):
                raise ValueError((name,'incorrect remaining budget'))
            phases.extend(['generate']*(len(xs)-len(phases)))
        for phase,x,event in zip(phases,xs,r['events'],strict=True):
            status = 'gave_up' if x==ban else 'failed' if x==p.get('fail_at') else 'passed'
            feature = {'target:peak':float(p['bias']+x)} if 'bias' in p else {'target:reading':float(x)}
            raw = x+p['lo']
            if (event[:2]!=[phase,status] or event[3][0]['value']!=ref.encode(raw)
                    or event[4]!=feature):
                raise ValueError((name,'phase or score'))


def identity(k,seed,budget):
    lo,hi = k-2,k-1
    layers = (budget-1)%4
    base = dict(lo=lo,hi=hi,seed=0,budget=1,multiple=True,stop=False,
                phases=['generate','shrink'],layers=layers)

    def failure(mode,x):
        if mode in ('hidden','direct','mask'):
            context = ['KeyError',['same']]
            cause = {'hidden':None,'direct':context,'mask':['KeyError',[str(x)]]}
            return ['ValueError','outer',context,cause[mode]]
        a,b = ['ValueError',[str(x)]],['TypeError',[str(x)]]
        members = [a,b]
        if x==hi:
            members = dict(same=[a,b],reverse=[b,a],repeat=[a,b,a],
                           wrap=[['ExceptionGroup',[a,b]]])[mode]
        for _ in range(layers):
            members = [['ExceptionGroup',members]]
        return ['ExceptionGroup',members]

    for mode in ['hidden','direct','mask','same','reverse','wrap','repeat']:
        for inner in [0,3]:
            first,other = (hi,lo) if inner==0 else (lo,hi)
            p = dict(base,structure=mode,seed=inner)
            split = mode not in ('same','mask')
            finals = [hi,lo] if split else [lo]
            # Confirmation visits origins in a different order from reporting.
            last = [lo,hi] if mode in ('hidden','direct') else finals
            calls = [first]*6+[other]*(2 if split else 1)+last
            visits = [('generate',first),('shrink',other)]
            r = observed(p,calls,visits,finals,lambda x:'ValueError')
            errors = [failure(mode,x) for x in finals]
            r['failures'] = [['MultipleFailures',errors]] if split else errors
            yield mode+('-upper' if inner==0 else '-lower'),p,r

    for order,xs in [('saved',[hi,lo]),('ascending',[lo,hi]),('duplicate',[lo,lo,hi])]:
        for edit,allow in [('both',None),('fix-upper',hi),('fix-lower',lo)]:
            p = dict(base,structure='mask',seed=seed,budget=budget,allow_value=allow,
                     blob=[canonical((x,)) for x in xs])
            calls = [x for x in xs for _ in range(4 if x==allow else 1)]
            errors = [failure('mask',x) for x in xs if x!=allow]
            failures = [['MultipleFailures',errors]] if len(errors)>1 else errors
            yield order+'-'+edit,p,dict(calls=calls,events=[],hints=[],failures=failures)
            if order=='saved' and edit=='both':
                captured = dict(p,recordings=0)
                del captured['blob']
                yield 'captured',captured,dict(calls=calls,events=[],hints=[],failures=failures)


def publication(k,seed,budget):
    """Only a confirmed final failure is visible outside the phase mask."""
    base = dict(structure='publication',lo=0,hi=k+7,seed=seed,budget=budget,
                phases=['generate'],strict='error')
    raw = ref.record(dict(kind='integer',lo=0,hi=k+7),seed,budget=budget)
    x = raw['trace'][0]['draws'][0]
    for mask in ('generate','hidden'):
        visible = ['generate'] if mask=='generate' else []
        for mode in ('stable','pass','reject','replace','extra'):
            for change in ([6] if mode=='stable' else [5,6]):
                p = dict(base,mode=mode,change=change,visible=visible)
                stable = mode=='stable'
                r = observed(p,[x]*change,[('generate',x)] if visible else [],
                             [x] if stable else [],lambda v:'ValueError')
                for event in r['events']:
                    visit = 1 if event[0] else 6
                    event.extend([visit,{'visit-'+str(visit):''}])
                if not stable:
                    r['failures'] = [['Flaky',[]]]
                yield f'{mask}-{mode}-{change}',p,r
    for mode in ('pass','reject','replace'):
        p = dict(base,mode=mode,change=1,blob=canonical((x,)))
        changed = mode=='replace'
        yield 'replay-'+mode,p,dict(calls=[x]*(1 if changed else 4),events=[],hints=[],
            failures=[['TypeError',[str(x)]]] if changed else [['DidNotReproduce',[]]])


def confirmation(k,seed,budget):
    x = k-2
    base = dict(lo=x,hi=x,seed=seed,budget=budget,phases=['generate'])
    def outer(kind,i):
        return ['ValueError','outer',[kind,[str(i)]],None]
    for mode in ['type','site']:
        for switch in range(2,8):
            p = dict(base,structure=mode,switch=switch,strict='error')
            changed = switch<=6
            finals = [] if changed else [x]
            r = observed(p,[x]*min(switch,6),[('generate',x)],finals,lambda v:'ValueError')
            r['failures'] = [['Flaky',[]]] if changed else [outer('KeyError',6 if mode=='type' else 0)]
            yield f'{mode}-{switch}',p,r
    # Capture the actual graph independently, then give both processes
    # the same bytes, including when native generation cannot emit them.
    import base64
    import zlib
    from pair_replay import body
    source = dict(base,structure='type',switch=2,strict='quiet')
    generated, = execute([[('graph',source,None)]],'-I')
    graph, = generated[0]['hints']
    encoded = base64.b64decode(graph,validate=True)
    state = zlib.decompress(encoded[1:]) if encoded[0]==3 else encoded[1:]
    if (encoded[0] not in (2,3) or state[:5]!=bytes([255]*4+[3])
            or int.from_bytes(state[13:17],'little')!=1 or body([x]) not in state[17:]):
        raise ValueError('not a one-choice version 3 graph')
    for switch in range(2,7):
        # Earlier changes re-enter confirmation. Changing on the final
        # callback leaves the exception from that visit with no recording.
        count = 32 if switch==2 else 8 if switch==6 else 57+switch
        p = dict(base,structure='type',switch=switch,strict='quiet')
        r = observed(p,[x]*count,[('generate',x)],[] if switch==6 else [x],lambda v:'ValueError')
        if switch!=6:
            r['hints'] = [graph]
        r['failures'] = [outer('IndexError',6 if switch==6 else count)]
        yield f'quiet-{switch}',p,r
    for name,until,extra in [('first',1,False),('last',29,False),('late',30,False),
                             ('diverge',29,True),('exhaust',30,True)]:
        p = dict(source,blob=graph,until=until,extra=extra)
        error = (['DidNotReproduce',[]] if until>29 else
                 outer('IndexError' if until>1 else 'KeyError',until))
        yield 'graph-'+name,p,dict(calls=[x]*min(until,29),events=[],hints=[],failures=[error])
    for name,switch in [('initial',2),('replacement',1),('repair',1)]:
        p = dict(base,structure='type',strict='error',switch=switch,recording=5,repair=name=='repair')
        error = ['DidNotReproduce',[]] if p['repair'] else outer('IndexError' if switch==1 else 'KeyError',1)
        yield name,p,dict(calls=[x]*(4 if p['repair'] else 1),events=[],hints=[],failures=[error])


def signals(k,seed,budget):
    layers = (k-2)%10
    base = dict(lo=0,hi=3,seed=0,phases=['generate','shrink'],budget=max(5,budget),
                structure='signals',layers=layers)
    def mixed(wrapped=False,reverse=False):
        user = ['ValueError',['1']]
        leaves = [['AssumeFailed',[]],['InvalidArgument',['bad']],
                  ['ExceptionGroup',[user]] if wrapped else user]
        group = ['BaseExceptionGroup',leaves[::-1] if reverse else leaves]
        for _ in range(layers):
            group = ['BaseExceptionGroup',[group]]
        return ['BaseExceptionGroup',[['StopTest',[]],group]]
    for name,wrapped in [('mixed',False),('nested',True)]:
        p = dict(base,wrap=wrapped)
        calls = [0]+[3]*6+[0,1,2,1]+([1,2] if wrapped else [])
        visits = [('generate',0),('generate',3),('shrink',0),('shrink',1),('shrink',2)]
        r = observed(p,calls,visits,[1],lambda x:'ValueError')
        for e in r['events']:
            if e[2]['x_1']==0:
                e[1] = 'gave_up'
        r['failures'] = [mixed(wrapped)]
        yield name,p,r
    for name,remove,reverse in [('original',False,False),('reverse',False,True),
                                ('reject',True,False),('invalid',True,True)]:
        p = dict(base,seed=seed,recording=0,remove=remove,reverse=reverse)
        error = mixed(reverse=reverse)
        if remove:
            error = ['InvalidArgument',['bad']] if reverse else ['DidNotReproduce',[]]
        yield name,p,dict(calls=[1]*(4 if name=='reject' else 1),events=[],hints=[],failures=[error])


def walks(k,seed,budget):
    """Record real failure graphs. Replay edited paths through both public APIs."""
    import base64
    import zlib
    shift = k-2
    depth = (budget-1)%3
    def draw(i,wide=False,stream=0):
        return dict(low=shift+(0 if wide else i),high=shift+(9 if wide else i),stream=stream)
    def span(i,*body,discard=False):
        return dict(span=i+shift,body=list(body),discard=discard)
    def route(route,wide=False):
        blocks = []
        for i in route:
            node = draw(i,wide)
            for j in range(depth):
                node = span(100+j,node)
            blocks.append(span(i,node))
        return blocks
    def flag(p):
        return dict(probability=p)
    def clone(order,n=2,wide=False):
        return [dict(clone=True) for _ in range(n)]+[draw(i,wide,i%3) for i in order]
    a,b = draw(3),draw(7)
    training = {
        'bridge':[route([1,2,4,5]),route([1,3,4,6])],
        'apart':[route([1,2,5]),route([1,3,6])],
        'siblings':[[span(1,a),span(1,b)]],
        'bare':[[a,b]],'forced':[[a,flag(1.),b]],'fair':[[a,flag(.5),b]],
        'clone':[clone([1,2,3])],
    }
    sources = []
    for name,paths in training.items():
        for graph in [False,True]:
            q = dict(paths=paths if graph else paths[:1],change=graph,phases=['generate'],seed=0,budget=1)
            sources.append((('graph-' if graph else 'flat-')+'save-'+name,q,None))
    captures, = execute([sources],'-I')
    blobs = {}
    def values(program):
        for op in program:
            if 'span' in op:
                yield from values(op['body'])
            elif 'probability' in op:
                yield op['probability']==1
            elif 'clone' in op:
                yield 'clone'
            elif 'low' in op:
                yield op['low']
    for (key,q,_),r in zip(sources,captures,strict=True):
        graph = q['change']
        cycle = [list(values(path))+['end'] for path in q['paths']]
        count = 32 if graph else 6
        if (difference([cycle[i%len(cycle)] for i in range(count)],r['calls'])
                or [e[:2] for e in r['events']]!=[['generate','failed'],[None,'failed']]
                or r['failures']!=[['ValueError',['hit']]]):
            raise ValueError((key,'training path',r['calls'][:2]))
        blob, = r['hints']
        raw = base64.b64decode(blob,validate=True)
        if raw[0] not in ((2,3) if graph else (0,1)):
            raise ValueError('wrong recording kind')
        if graph:
            state = zlib.decompress(raw[1:]) if raw[0]==3 else raw[1:]
            size = int.from_bytes(state[13:17],'little')
            nodes = int.from_bytes(state[17:21],'little')
            if size!=len(cycle[0])-1 or state[:5]!=bytes([255]*4+[3]):
                raise ValueError((key,'wrong graph length',size))
            if key.endswith(('bare','forced','fair')) and nodes!=(4 if key.endswith('fair') else 3):
                raise ValueError('forced edge counted')
        blobs[key] = blob
        yield key,q,r

    def edit(source,name,program,walk,tape,repair=False):
        for prefix,trace,limit in [('graph-',walk,29),('flat-',tape,4)]:
            blob = blobs[prefix+'save-'+source]
            # None marks successful completion, including a repaired predicate.
            reached = bool(trace) and trace[-1] is None
            delivered = [shift+v if type(v) is int else v for v in trace if v is not None]
            if reached:
                delivered.append('end')
            failed = reached and not repair
            p = dict(paths=[program],seed=seed,budget=budget,phases=['generate'],blob=blob,
                     until=30 if repair else 1)
            yield prefix+name,p,dict(calls=[delivered]*(1 if failed else limit),events=[],hints=[],
                                     failures=[['ValueError',['hit']]] if failed else [['DidNotReproduce',[]]])

    # Each edge must have been observed from the preceding state. The
    # shared fourth label permits suffixes from either training path.
    for source,labels in [('bridge',['1246','1345','1247','126','124']),
                          ('apart',['125','136','126','135'])]:
        routes = [[1,2,4,5],[1,3,4,6]] if source=='bridge' else [[1,2,5],[1,3,6]]
        edges = {(x,y) for path in routes for x,y in zip([0]+path,path)}
        for label in labels:
            path = list(map(int,label))
            served = []
            for x,y in zip([0]+path,path):
                if (x,y) not in edges:
                    break
                served.append(y)
            else:
                served.append(None)
            tape = routes[0][:len(path)]+[None]
            yield from edit(source,source+'-'+label,route(path,True),served,tape)
            if label=='1246':
                yield from edit(source,'bridge-repair',route(path,True),served,tape,True)

    left,right = span(1,draw(3,True)),span(1,draw(7,True))
    complete = [3,7,None]
    for name,program,walk in [('before',[span(1),left,right],[]),
                               ('discard',[span(1,discard=True),left,right],[]),
                               ('between',[left,span(1),right],[3]),
                               ('other',[left,span(2),right],complete),
                               ('nested',[left,span(1,right)],[3])]:
        yield from edit('siblings',name,program,walk,complete)

    T,F,B = flag(1.),flag(0.),flag(.5)
    a,b = draw(3,True),draw(7,True)
    for source,name,program,walk,tape in [
        ('bare','insert',[a,T,b],[3,True,7,None],[3,True]),
        ('bare','append',[a,b,T],[3,7,True,None],[3,7,True,None]),
        ('forced','omit',[a,b],complete,[3]),
        ('forced','flip',[a,F,b],[3,False,7,None],[3,False,7,None]),
        ('forced','unforce',[a,B,b],[3],[3,True,7,None]),
        ('fair','earlier',[a,T,B,b],[3,True],[3,True]),
        ('fair','later',[a,B,T,b],[3,False,True,7,None],[3,False,True]),
    ]:
        yield from edit(source,name,program,walk,tape)
    for name,n,order,walk,tape in [
        ('reorder',2,[2,1,3],[2,1,3,None],[2,1,3,None]),
        ('empty',3,[],[None],[None]),
        ('unused',3,[2,1],[2,1,None],[]),
        ('parent',3,[2,1,3],[2,1],[]),
    ]:
        returned = ['clone']*n
        yield from edit('clone',name,clone(order,n,True),returned+walk,returned+tape)


def rules(k,seed,budget):
    """Vary relative weights, rejection and the position of an invariant decision."""
    weight = k-1
    p = dict(steps=1,seed=7,budget=1,phases=['generate'],accept=2,base=k-2)
    inv = dict(p,seed=0,budget=max(4,budget),weights=[weight],visit=2)
    plans = [('weighted',dict(p,weights=[weight,9*weight])),
             ('reversed',dict(p,weights=[9*weight,weight])),
             ('sampled',dict(inv,always=False)),('always',dict(inv,always=True))]
    sources, = execute([[(name,q,None) for name,q in plans]],'-I')
    for (name,q),r in zip(plans,sources,strict=True):
        rule = 'always' not in q
        path = ('AB' if name=='weighted' else 'AA') if rule else 'A'
        checks = [0,1,2,2] if rule else [0,1,1]
        row = dict(path=path,accepted=int(rule),checks=checks,probes=[] if rule else checks)
        if rule:
            row.update(end=True,suffix=r['events'][0][3][-1]['value'])
            if k==2 and row['suffix']!=(2 if name=='weighted' else 0):
                raise ValueError('wrong suffix')
        if (r['calls']!=[row]*6 or r['failures']!=[['ValueError',[str(row.get('suffix',1))]]]
                or len(r['hints'])!=1 or [e[0] for e in r['events']]!=['generate',None]):
            raise ValueError((name,'wrong generated schedule'))
        for _,status,_,nodes,spans in r['events']:
            if (status!='failed' or sum(s[-1] for s in spans)!=1 or
                    len(nodes)!=(11 if rule else 6 if q['always'] else 7)):
                raise ValueError((name,'wrong rejected span or choices'))
        yield name,q,r
    if sources[2]['hints']==sources[3]['hints']:
        raise ValueError('missing sampled decision')
    suffix = sources[0]['calls'][0]['suffix']
    for name,weights,accept in [('swap',[9,1],2),('one',[1],2),('early',[1,9],1),
                                ('none',[1,9],3),('repair',[1,9],3)]:
        q = dict(p,weights=weights,seed=seed,budget=budget,accept=accept,
                 repair=name=='repair',blob=sources[0]['hints'][0])
        path = 'AA' if name=='one' else 'A' if name=='early' else 'AB'
        row = dict(path=path,accepted=int(accept<3),checks=[0,1,1] if accept==1 else [0,1,2,2],
                   probes=[],end=True)
        if accept!=1:
            row['suffix'] = suffix
        hit = name not in ('early','repair')
        error = ['ValueError',[str(suffix)]] if hit else ['DidNotReproduce',[]]
        yield name,q,dict(calls=[row]*(1 if hit else 4),events=[],hints=[],failures=[error])
    for src,label in [(2,'sampled'),(3,'always')]:
        for edit,always,visit in [('same',src==3,2),('toggle',src!=3,2),
                                  ('first',src!=3,1),('repair',src==3,3)]:
            q = dict(inv,seed=seed,always=always,visit=visit,blob=sources[src]['hints'][0])
            interrupted = label=='always' and edit=='toggle'
            n = 2 if label=='sampled' and edit=='toggle' else 1
            checks = list(range(n+1))
            if not interrupted and visit!=1:
                checks.append(n)
            row = dict(path='A'*n,checks=checks,probes=checks,accepted=n-1)
            if visit==3:
                row['end'] = True
            hit = not interrupted and visit!=3
            error = ['ValueError',[str(n)]] if hit else ['DidNotReproduce',[]]
            yield label+'-'+edit,q,dict(calls=[row]*(1 if hit else 4),events=[],hints=[],failures=[error])


def attempts(k,seed,budget):
    """Exercise the attempt limit before and immediately after the first success."""
    steps = 2+budget%4
    p = dict(steps=1,seed=0,budget=1,phases=['generate'],weights=[1,1],base=k-2)
    plans = [(name,dict(p,accept=n)) for name,n in [('before',999),('at',1000),('never',1001)]]
    for name,start in [('fill',9*steps+1),('partial',10*steps-1),
                       ('early-cap',10*steps),('late-cap',10*steps+1)]:
        plans.append((name,dict(p,steps=steps,seed=seed,accept=start)))
    sources, = execute([[(name,q,None) for name,q in plans]],'-I')
    for (name,q),r in zip(plans,sources,strict=True):
        limit = q['steps']*10
        start = q['accept']
        # The larger allowance expires as soon as a step succeeds.
        total = min(max(1000,limit),max(start,min(start+q['steps']-1,limit)))
        accepted = max(0,total-start+1)
        row = r['calls'][0]
        if (len(row['path'])!=total or row['accepted']!=accepted or not row['end']
                or row['checks']!=list(range(total+1))+[total] or r['calls']!=[row]*6
                or r['failures']!=[['ValueError',[str(row['suffix'])]]]
                or len(r['hints'])!=1 or [e[0] for e in r['events']]!=['generate',None]):
            raise ValueError((name,'wrong attempt limit',total,len(row['path'])))
        for _,status,_,nodes,spans in r['events']:
            if (status!='failed' or sum(s[-1] for s in spans)!=total-accepted
                    or nodes[-1]['value']!=row['suffix'] or not nodes[-2]['was_forced']
                    or nodes[-2]['value'] is not False):
                raise ValueError((name,'wrong stop or discarded count'))
        yield name,q,r
    before,at,never = sources[:3]
    if (at['hints']!=never['hints'] or at['events'][0][3]!=never['events'][0][3]
            or before['hints']==at['hints'] or at['calls'][0]['path'][:-1]!=before['calls'][0]['path']):
        raise ValueError('expected equal cap recordings and a distinct shorter prefix')
    for name,source,start in [('extend',before,1001),('cut',at,999),('reject',at,1001)]:
        old = source['calls'][0]
        row = dict(old,accepted=int(start==999))
        if name=='cut':
            row = dict(before['calls'][0])
            del row['suffix']
        for repair in [False,True]:
            q = dict(p,seed=seed,budget=budget,blob=source['hints'][0],accept=start,repair=repair)
            hit = not repair and 'suffix' in row
            error = ['ValueError',[str(row['suffix'])]] if hit else ['DidNotReproduce',[]]
            yield name+('-repair' if repair else ''),q,dict(
                calls=[row]*(1 if hit else 4),events=[],hints=[],failures=[error])


def handoff(k,seed,budget):
    """Capture before the visit, route at delivery, count generation once."""
    hi = k+7
    run = ref.record(dict(kind='integer',lo=0,hi=hi),seed,budget=budget)
    x = run['trace'][0]['draws'][0]
    blob = canonical((x,))
    node = observed(dict(lo=0,hi=hi),[],[],[x],lambda v:'ValueError')['events'][0][3]
    def step(mode,at,abort=False,replay=False):
        p = dict(handoff=mode,seed=seed,budget=budget,hi=hi,at=at,abort=abort)
        installed = mode in ('global','local','delivery','raise')
        during = mode in ('delivery','raise')
        events = []
        if replay:
            p['blob'] = blob
        elif not abort and (installed or at<6):
            item = [None,'failed',node,{'ordinal':6.,'visit':'','target:score':6.}]
            events.append(['old','local',6,item] if during else ['new','global',6,item])
            if mode=='raise':
                events.append(['error','local',6,['RuntimeError','final observer']])
        if not replay and (installed or at==1):
            lines = ['Statistics (over 1 test cases):','* visit: 100.0% of test cases',
                     '* ordinal: count 1, min 1, median 1, mean 1.00, p90 1, max 1',
                     '- 0 passing, 1 failing, and 0 invalid test cases',
                     '- Found 1 distinct error in this phase','- Highest target score: 1  (label="score")']
        else:
            lines = ['Statistics (over 0 test cases): no events were recorded; '
                     'record them with tc.event(..) or tc.event_value(..)']
        lines.append('- Stopped because '+('test was flaky' if abort else 'nothing left to do'))
        summary = ['Hegel Statistics',lines]
        n = 4 if replay else 6
        events.append(['old','local',n,summary] if during and abort else ['new','global',n,summary])
        failure = ['DidNotReproduce',[]] if replay else ['Flaky',[]] if abort else ['ValueError',[str(x)]]
        label = 'repair' if replay else 'abort' if abort else 'fail'
        return f'{mode}-{at}-{label}',p,dict(calls=[x]*n,events=events,failures=[failure],
                                             hints=[] if replay or abort else [blob])

    for mode in ('none','parent','global','local','delivery','raise'):
        for at in ((1,5,6) if mode in ('none','parent') else (6,)):
            yield step(mode,at)
        if mode!='raise':
            yield step(mode,6,abort=True)
    yield step('none',1,replay=True)
    yield step('global',1,replay=True)


def listeners(k,seed,budget):
    count, copies = 1+(budget-1)%3, 1+seed%3
    node = observed(dict(lo=k,hi=k),[],[('generate',k)],[],None)['events'][0][3]
    summary = ['Hegel Statistics']
    for mode in ('parent','child','body','delivery','raise'):
        for fail in (True,False):
            p = dict(listeners=mode,x=k,seed=seed,budget=count,copies=copies,
                     threshold=k if fail else k+1)
            calls,events = [],[]
            def visit(stage,enabled=True):
                hit = stage=='first' and fail
                calls.extend([[stage,k]]*(6 if hit else count))
                events.append([stage,'enabled','',enabled])
                if hit:
                    return [['generate','failed',node],[None,'failed',node],summary]
                return [['generate','passed',node]]*count+[summary]

            def send(stage,name,items,n=1,scope='local'):
                for item in items:
                    events.extend([[stage,name,scope,item]]*n)

            first = visit('first')
            if mode in ('parent','child'):
                send('first','old',first,copies)
                send('first','old',first,scope='global')
                child = visit('child')
                send('child','old',child,scope='global')
                if mode=='child':
                    send('child','old',child)
                    visit('after-child')  # Parent locals still enable observation.
                joined = visit('joined')
                send('joined','old',joined,copies)
                if mode=='parent':
                    send('joined','old',joined,scope='global')
                send('outside','old',visit('outside',copies>1),copies-1)
                for i in range(copies):
                    stage = 'remove-'+str(i)
                    remaining = max(0,copies-2-i)
                    send(stage,'old',visit(stage,remaining>0),remaining)
            else:
                send('first','guard',first)
                split = int(mode!='body')
                send('first','old',first[:split])
                send('first','new',first[split:])
                if mode=='raise':
                    events.append(['first','unraisable','',['RuntimeError','listener']])
                second = visit('second')
                for name in ('guard','new'):
                    send('second',name,second)
                visit('outside',False)
            if fail:
                calls.extend([['repair',k]]*4)
                send('repair','guard',[summary])
            events.sort(key=lambda e:e[1:3])
            yield mode+('-fail' if fail else '-pass'),p,dict(
                calls=calls,events=events,hints=[canonical((k,))] if fail else [],
                failures=[['ValueError',[str(k)]],['DidNotReproduce',[]]] if fail else [])


def reentrant(k,seed,budget):
    outer = [k+i for i in range(1+seed%3)]
    count = 1+(budget-1)%3
    summary = ['summary','Hegel Statistics']

    def case(phase,xs,status='failed'):
        nodes = [observed(dict(lo=x,hi=x),[],[('generate',x)],[],None)['events'][0][3][0]
                 for x in xs]
        return [phase,status,nodes]

    stages = [case('generate',outer),case('final',outer),summary,summary]
    for shape,inner in [('same',outer),('longer',outer+[k+3])]:
        for index,trigger in enumerate(['generate','final','summary']):
            for fail in (True,False):
                p = dict(outer=outer,inner=inner,trigger=trigger,seed=seed,budget=count,
                         threshold=inner[-1]+int(not fail))
                split = 1 if index==0 else 6
                calls = [['outer',False,outer]]*split
                calls += [['inner',False,inner]]*(6 if fail else count)
                hints,failures = [],[]
                if fail:
                    calls += [['inner',True,inner]]*4
                    hints.append(['inner',canonical(tuple(inner))])
                    failures.append(['inner','DidNotReproduce'])
                    visits = [case('generate',inner),case('final',inner),summary,summary]
                else:
                    visits = [case('generate',inner,'passed')]*count+[summary]
                calls += [['outer',False,outer]]*(6-split)+[['outer',True,outer]]*4
                hints.append(['outer',canonical(tuple(outer))])
                failures += [['ValueError','outer'],['outer','DidNotReproduce']]
                events = [['outer',*e] for e in stages[:index+1]]
                events += [[sink,*e] for e in visits for sink in ('outer','nested')]
                if fail:
                    events.append(['hook','ValueError','inner'])
                events += [['outer',*e] for e in stages[index+1:]]
                name = shape+'-'+trigger+('-fail' if fail else '-pass')
                yield name,p,dict(calls=calls,events=events,hints=hints,failures=failures)


def octets(k,seed,budget):
    import base64
    # Plain generation seeds with ff in both the one- and two-byte profiles.
    inner = [7,17,28,43,63,110,128,187][(k-2+3*(budget-1))%8]
    width = 3+k%6
    pad = '00'*(width-1)
    for name,lo,hi,s,center,path in [
        ('carry',1,2,inner,256,['ff','0100','0102','00ff']),
        ('bounded',1,1,inner,256,['ff','fe']),
        ('empty',0,2,inner,1,['','01','03','00']),
        ('padded',width,width,seed,1,[pad+'00',pad+'01']),
    ]:
        raw = ref.record(dict(kind='list'),s,generator=ref.g.binary(min_size=lo,max_size=hi),budget=10)
        warm = [e['draws'][0].hex() for e in raw['trace']]
        fail = path[-1]
        def score(x):
            return -abs(int(x or '0',16)-center)
        if max(warm,key=score)!=path[0] or fail in warm:
            raise ValueError((name,'unexpected leader or premature failure',warm))
        p = dict(lo=lo,hi=hi,seed=s,center=center,octets=fail,budget=14+budget%7,
                 phases=['generate','target'])
        data = bytes.fromhex(fail)
        blob = base64.b64encode(b'\x00\x01\x00\x00\x00\x03'+len(data).to_bytes(4,'little')+data).decode()
        events = []
        visits = [('generate',x) for x in warm]+[('target',x) for x in path]+[(None,fail)]
        for phase,x in visits:
            value = bytes.fromhex(x)
            node = dict(type='bytes',value=['bytes',base64.b64encode(value).decode()],
                        constraints=dict(min_size=lo,max_size=hi),was_forced=False)
            events.append([phase,'failed' if x==fail else 'passed',{'x_1':repr(value)},[node],
                           {'target:byte':float(score(x))}])
        failure = ['ValueError',[fail]]
        yield name,p,dict(calls=warm+path+[fail]*5,events=events,hints=[blob],failures=[failure])
        for edit in ('replay','repair','short'):
            q = dict(p,blob=blob,lo=0,hi=len(data)-int(edit=='short'))
            if edit=='repair':
                q['hi'] = len(data)+1
                q['octets'] = fail[2:] if fail.startswith('00') else '00'+fail
            calls = [fail] if edit=='replay' else [fail]*4 if edit=='repair' else [None]*4
            error = failure if edit=='replay' else ['DidNotReproduce',[]]
            yield name+'-'+edit,q,dict(calls=calls,events=[],hints=[],failures=[error])


def suffix(k,seed,budget):
    hi,width = 1000000+k-2,k+7
    def draws(limit):
        plain = ref.record(dict(kind='integer',lo=0,hi=limit),seed,budget=12)
        return [e['draws'][0] for e in plain['trace']]
    warm = draws(hi)[:10]
    m = max(warm)
    last = list(range(1,1+(budget-1)%4))
    # A new slot consumes a compatible existing choice, or the first
    # fresh draw from the twelfth generation stream if the tape ended.
    y = last[0] if last else draws(width)[11]
    if not 0<m<=hi-6 or y>=width:
        raise ValueError('need two improving steps and an interior suffix')
    base = dict(m=m,seed=seed,width=width,hi=hi,phases=['generate','target'])
    for name,mode in [('grow','grow'),('drop','drop'),('flat','flat'),('range','replace'),
                      ('kind','bit'),('accept','grow'),('reject','grow')]:
        tie = name not in ('accept','reject')
        ban = m+3 if name=='reject' else None
        fail = None if tie else [m+1,y+1]+last
        p = dict(base,suffix=mode,tail=len(last),tie=tie,ban=ban,fail_row=fail,budget=13 if tie else 14)
        before = [width+1] if mode in ('drop','replace','bit') else []
        after = {'grow':[y],'drop':[],'flat':[],'replace':[1],'bit':[True]}[mode]
        def row(x):
            return [x]+(before if x<=m else after)+last
        trials = [row(m),row(m+1),row(m-1 if tie and mode=='grow' else m+3)]
        if name=='accept':
            trials.append(row(m+6))
        if name=='reject':
            trials.extend([row(m+1),fail])
        visits = [('generate',row(x)) for x in warm]+[('target',r) for r in trials]
        hit = name=='reject'
        calls = [r for _,r in visits]
        if hit:
            calls.extend([fail]*5)
            source = dict(p,blob=canonical(tuple(fail)))
            visits.append((None,fail))
        events = []
        for phase,r in visits:
            x = r[0]
            nodes = []
            for i,v in enumerate(r):
                if type(v) is bool:
                    nodes.append(dict(type='boolean',constraints=dict(p=0.5),value=v,was_forced=False))
                    continue
                bounds = (0,hi) if i==0 else (0,width) if i==1 and x>m and after else (v,v)
                limits = dict(min_value=bounds[0],max_value=bounds[1],weights=None,shrink_towards=0)
                nodes.append(dict(type='integer',constraints=limits,value=v,was_forced=False))
            status = 'gave_up' if x==ban else 'failed' if r==fail else 'passed'
            events.append([phase,status,{f'v_{i+1}':v for i,v in enumerate(r)},nodes,
                           {'target:s':float(m if tie and x>m else x)}])
        failure = ['ValueError',[str(m+1)]]
        yield name,p,dict(calls=calls,events=events,hints=[source['blob']] if hit else [],
                          failures=[failure] if hit else [],completed=[r[0]!=ban for r in calls])
    for name,edit in [('replay',{}),('repair',dict(fail_row=None)),('ban',dict(ban=m+1)),
                      ('retype',dict(suffix='bit')),('extend',dict(tail=len(last)+1))]:
        q = dict(source,**edit)
        r = [m+1] if name=='retype' else source['fail_row']
        calls = [r]*(1 if name=='replay' else 4)
        error = failure if name=='replay' else ['DidNotReproduce',[]]
        yield name,q,dict(calls=calls,events=[],hints=[],failures=[error],
                          completed=[name in ('replay','repair')]*len(calls))


def minima(k,seed,budget):
    import base64
    import zlib
    # Inner seeds have two viable starting paths before value shrinking.
    inner = [0,1,2,3,4,5,7,8,9,10,11,12,14,15,18,21][seed%16]
    left = 3+(k-2)%7
    right = left+4+(budget-1)%6
    depth = (budget-1)%3
    def slot(label,lo,hi):
        op = dict(low=lo,high=hi)
        for index in range(depth):
            op = dict(span=10+index,body=[op])
        return dict(span=label,body=[op])
    sources = []
    for name in ('shared','apart','shared-bound','apart-bound','flat'):
        ids = [2] if name=='flat' else [2,3]
        paths = [[slot(i if name.startswith('apart') else 1,right+2 if i==3 and name.endswith('bound') else 0,100),slot(i,i,i)] for i in ids]
        p = dict(paths=paths,seed=inner,budget=1,change=name!='flat',
                 phases=['generate','shrink'],cutoffs=[left,right][:len(ids)])
        sources.append((name,p,None))
    captures, = execute([sources],'-I')
    for (name,p,_),r in zip(sources,captures,strict=True):
        flat = name=='flat'
        prefix = name if flat else 'graph-'+name
        minimum = right+2 if name.endswith('bound') else right
        values = [minimum if name.startswith('shared') else left,minimum][:len(p['paths'])]
        paths = p['paths']
        size = len(paths)
        error = ['ValueError',['hit']]
        if r['failures']!=[error] or len(r['hints'])!=1:
            raise ValueError((name,'missing failure'))
        blob, = r['hints']
        if flat:
            if blob!=canonical((left,2)):
                raise ValueError('wrong flat minimum')
        else:
            raw = base64.b64decode(blob,validate=True)
            graph = zlib.decompress(raw[1:]) if raw[0]==3 else raw[1:]
            if raw[0] not in (2,3) or graph[:5]!=b'\xff'*4+b'\x03':
                raise ValueError('missing version three graph')
        events = r['events']
        phases = [e[0] for e in events]
        if (phases!=['generate']+['shrink']*(len(events)-2)+[None]
                or (name!='shared-bound' and not any(e[1]=='passed' for e in events))
                or events[0][3][0]['value']<=max(values)
                or not any(e[:2]==['shrink','failed'] for e in events)):
            raise ValueError((name,'missing shrink judgment'))
        for i,call in enumerate(r['calls']):
            if flat and call==[2]:
                continue
            x,tag,end = call
            if end!='end' or tag!=2+i%size or not 0<=x<=100:
                raise ValueError((name,'wrong path',i,x,tag))
        for phase,status,args,nodes in events:
            if flat and phase=='shrink' and status=='gave_up' and [n['value'] for n in nodes]==[2]:
                continue
            x,tag = (node['value'] for node in nodes)
            expected = 'failed' if x>=p['cutoffs'][tag-2] else 'passed'
            if (args or status!=expected or tag not in range(2,2+size)
                    or (phase is None and x!=values[tag-2])):
                raise ValueError((name,'bad judgment',phase,status,x,tag,values))
        yield prefix+'-save',p,r
        checks = [('left',[0],[left])]
        if not flat:
            checks += [('right',[1],[right]),('tighten',[0,1],[left+1,right]),
                       ('shift',[0,1],[left+1,right+1])]
        checks += [('repair',list(range(size)),[x+1 for x in values])]
        for edit,order,limits in checks:
            q = dict(p,change=False,paths=[paths[i] for i in order],cutoffs=limits,blob=blob)
            calls = []
            failure = ['DidNotReproduce',[]]
            for attempt in range(4 if flat else 29):
                j = attempt%len(order)
                index = order[j]
                calls.append([values[index],index+2,'end'])
                if values[index]>=limits[j]:
                    failure = error
                    break
            yield prefix+'-'+edit,q,dict(calls=calls,events=[],hints=[],failures=[failure])


def spines(k,seed,budget):
    # Warm-up seeds reaching both orientations with an integer of at least three.
    inner = [0,2,3,5,6,7,8,9,12,14,17,18,21,24,32,34][(seed+k-2)%16]
    cutoff = 2+(k-2)%2
    for side,name in enumerate(('left','right')):
        p = dict(seed=inner,budget=45+budget,levels=3,leaves=3,hi=9,threshold=cutoff,
                 side=side,phases=['generate','shrink'])
        tree = [0,0]
        tree[side] = [0,0]
        row = [tree,cutoff]
        yield name,p,row
        if side:
            yield 'forced',dict(p,levels=2),row
        for edit,options in [('repeat',{}),('deeper',dict(levels=4,leaves=5)),
                              ('shallow',dict(levels=1)),('two',dict(leaves=2)),
                              ('one',dict(leaves=1)),('mirror',dict(side=1-side)),
                              ('raise',dict(threshold=cutoff+1)),
                              ('filter',dict(threshold=cutoff+1,filtered=True))]:
            q = dict(p,blob=spine_blob(tree,cutoff),**options)
            hit = edit in ('repeat','deeper')
            count = 1 if hit else 4
            draws = [] if edit in ('shallow','one','two') else [tree] if edit=='filter' else row
            error = ['ValueError',[str(cutoff)]] if hit else ['DidNotReproduce',[]]
            yield name+'-'+edit,q,dict(calls=[draws]*count,events=[],hints=[],failures=[error],
                                       branches=[dict(shallow=1,one=0).get(edit,2)]*count)


def spine_blob(tree,cutoff):
    from tree_markers import FALSE, TRUE, number
    from wide_replay import envelope
    def visit(t):
        if type(t) is int:
            return [FALSE,number(t)]
        return [TRUE]+visit(t[0])+visit(t[1])
    records = [FALSE]+visit(tree)+[FALSE,number(cutoff)]
    return envelope(len(records).to_bytes(4,'little')+b''.join(records),compressed=True)


def verify_spines(history,results):
    from oracle import validate_tree
    for (name,p,expected),r in zip(history,results,strict=True):
        if 'blob' in p:
            if difference(expected,r):
                raise ValueError((name,difference(expected,r)))
            continue
        tree,cutoff = expected
        if (r['hints']!=[spine_blob(tree,cutoff)] or r['calls'][-1]!=expected
                or r['branches'][-1]!=2 or r['failures']!=[['ValueError',[str(cutoff)]]]):
            raise ValueError((name,'wrong tree minimum',r['calls'][-1],r['hints']))
        if (not any(not row for row in r['calls'])
                or not any(e[:2]==['shrink','failed'] for e in r['events'])
                or r['events'][-1][:2]!=[None,'failed']):
            raise ValueError((name,'did not exercise recursive shrinking'))
        program = dict(kind='tree',lo=0,hi=p['hi'],leaves=p['leaves'],depth=p['levels'])
        for phase,status,args,nodes in r['events']:
            if 'after_1' not in args:
                if status!='gave_up':
                    raise ValueError((name,'missing continuation',phase,status))
                continue
            t,x = args['tree_1'],args['after_1']
            validate_tree(program,dict(choice_nodes=nodes[:-1],verdict='pass',draws=[t]))
            fails = type(t) is list and type(t[p['side']]) is list and x>=cutoff
            if status!=('failed' if fails else 'passed') or nodes[-1]['value']!=x:
                raise ValueError((name,'wrong continuation verdict',phase,status,t,x))
        forced = sum(n['was_forced'] for n in r['events'][-1][3])
        if forced!=(2 if p['levels']==2 else 0):
            raise ValueError((name,'wrong forced count',forced))


def spine_witness(r):
    if not r['events']:
        return r
    return dict(calls=len(r['calls']),events=len(r['events']),last=r['calls'][-1],
                interrupted=[sum(len(row)==n for row in r['calls']) for n in (0,1)],
                final_nodes=r['events'][-1][3],failures=r['failures'],hints=r['hints'])


def grammar(k,seed,budget):
    from mixed_campaign import payload
    from pair_replay import body
    import unicodedata

    def marker(name):
        return '<<EXPLICIT_'+name+'_392f5a5e9326>>'

    def record(program):
        return execute([[('save',program,None)]],'-I')[0][0]

    def event(p,phase,values,text=None):
        nodes = []
        for value in values:
            if type(value) is str:
                constraints = dict(intervals=[[0,55295],[57344,1114111]],min_size=0,max_size=2**64-1)
                nodes.append(dict(type='string',value=value,constraints=constraints,was_forced=False))
            else:
                limits = dict(min_value=0,max_value=p['alphabet_end'],weights=None,shrink_towards=0)
                nodes.append(dict(type='integer',value=value,constraints=limits,was_forced=False))
        args = {} if text is None else dict(text_1=text,after_1=values[-1])
        return [phase,'gave_up' if text is None else 'failed',args,nodes]

    def save(name,p,r,prior,row,choices):
        blob, = r['hints']
        raw = len(choices).to_bytes(4,'little')
        for value in choices:
            if type(value) is str:
                raw += b'\x04'+len(value).to_bytes(4,'little')+value.encode('utf-32le')
            else:
                raw += body([value])[4:]
        if payload(blob)!=raw:
            raise ValueError((name,'wrong template or hidden terminal choices'))
        events = [event(p,'generate',nodes) for _,nodes in prior]
        events.extend(event(p,phase,choices,row[-2]) for phase in ['generate',None])
        return name,p,dict(calls=[call for call,_ in prior]+[row]*6,events=events,hints=[blob],
                           failures=[['ValueError',[str(row[-1])]]])

    def replay(name,q,row,hit):
        error = ['ValueError',[str(row[-1])]] if hit else ['DidNotReproduce',[]]
        return name,q,dict(calls=[row]*(1 if hit else 4),events=[],hints=[],failures=[error])

    prefix = ['a','λ','雪','🌱'][(k-2)%4]*(1+(budget-1)%3)
    long = ['e\u0301','a\u030a','n\u0303'][seed%3]
    short = '🙂'
    cap = len(prefix)+1
    inner = [6,47,62,74,92,133,156,158][(seed+budget-1)%8]
    p = dict(grammar=f'start: "{prefix}" X\n%declare X\n',cap=cap,alphabet_end=1,
             seed=inner,budget=1,phases=['generate'],goal=None,
             terminals={'X':dict(values=[short,long])})
    r = record(p)
    rejected = len(r['calls'])-6
    final = r['calls'][-1]
    tries = len(final)-2
    if rejected<1 or tries not in (2,3):
        raise ValueError(('missing retry or exhaustion',inner))
    template = prefix+marker('X')
    prior = [([['X',1]]*3,[template,1]*3)]*rejected
    attempted = [['X',1]]*(tries-1)+[['X',0]]
    choices = [template,1]*(tries-1)+[template,0,final[-1]]
    row = attempted+[prefix+short,final[-1]]
    yield save('fit',p,r,prior,row,choices)
    q = dict(p,blob=r['hints'][0],goal=final[-1])
    yield replay('fit-repeat',q,row,True)
    yield replay('fit-repair',dict(q,goal=1-final[-1]),row,False)
    yield replay('fit-less',dict(q,cap=cap-1),attempted,False)
    yield replay('fit-more',dict(q,cap=cap+1),[['X',1],prefix+long],False)
    composed = unicodedata.normalize('NFC',long)
    yield replay('fit-compose',dict(q,terminals={'X':dict(values=[short,composed])}),
                 [['X',1],prefix+composed],False)
    yield replay('fit-transport',dict(q,raw=tries),choices,True)

    names = 'ABCD'[:2+(budget-1)%3]
    limit = 9+(k-2)%13
    terms = {s:dict(values=[s+str(i) for i in range(limit+1)]) for s in names}
    source = 'start: '+' ":" '.join(names)+'\n%declare '+' '.join(names)+'\n'
    # Select a witness where losing the last silent draw changes the suffix.
    for offset in range(32):
        p = dict(grammar=source,cap=4*len(names),seed=seed+offset,budget=1,
                 terminals=terms,alphabet_end=limit,phases=['generate'],goal=None)
        r = record(p)
        final = r['calls'][-1]
        digits = [i for _,i in final[:-2]]
        if digits[-1]!=final[-1]:
            break
    else:
        raise ValueError('missing distinct suffix')
    template = ':'.join(map(marker,names))
    text = ':'.join(s+str(i) for s,i in zip(names,digits,strict=True))
    calls = [[s,i] for s,i in zip(names,digits)]
    row = calls+[text,final[-1]]
    yield save('slots',p,r,[],row,[template]+digits+[final[-1]])
    q = dict(p,blob=r['hints'][0],goal=final[-1])
    yield replay('slots-repeat',q,row,True)
    yield replay('slots-order',dict(q,terminals=dict(reversed(list(terms.items())))),row,True)
    wrapper = source.replace('start:', 'start: inner\ninner:')
    yield replay('slots-wrapper',dict(q,grammar=wrapper),row,True)
    yield replay('slots-delimiter',dict(q,grammar=source.replace('":"','"/"')),[],False)
    constant = dict(terms)
    constant[names[-1]] = dict(constant=names[-1]+str(digits[-1]))
    shifted = calls[:-1]+[text,digits[-1]]
    yield replay('slots-remove',dict(q,terminals=constant),shifted,False)
    yield replay('slots-move',dict(q,terminals=constant,goal=digits[-1]),shifted,True)


def clocks(k,seed,budget):
    import datetime as dt
    from mixed_campaign import payload
    from tree_markers import number, TRUE, FALSE
    base = dt.datetime(2000,1,1)+dt.timedelta(days=k-2)
    # These seeds draw unequal bits at the fold and the continuation.
    inner = [1,2,6,9,11][seed%5]
    first = inner in (1,2)
    unit = ['hours','minutes','seconds'][(budget-1)%3]
    width = {'hours':3600,'minutes':60,'seconds':1}[unit]
    jump = [3600,1800,900,7200][(k-2)%4]

    def wall(offset,fold,skipped=False):
        local = base.replace(tzinfo=dt.timezone(dt.timedelta(seconds=offset)))
        utc = (base-dt.timedelta(seconds=offset)).replace(tzinfo=dt.UTC)
        returned = base+dt.timedelta(seconds=jump if skipped else 0)
        return [local.isoformat(),fold,utc.isoformat(),returned.isoformat()]

    def moment(offset,instant):
        utc = base.replace(tzinfo=dt.UTC)+dt.timedelta(seconds=instant)
        local = utc.astimezone(dt.timezone(dt.timedelta(seconds=offset)))
        return [local.isoformat(),0,utc.isoformat(),local.replace(tzinfo=None).isoformat()]

    earlier = wall(0,0)
    later = wall(-jump,1)
    both = later if first else earlier
    gap = wall(0,0,True)
    p = dict(clock=base.isoformat(),offset=-jump,unit=unit,seed=inner,budget=1,
             phases=['generate'],goal=not first)
    half = width/2
    step = width/60
    low,high = half+step,width+half
    upper = moment(half,high)
    lower = moment(half-step,low)
    aware = dict(p,clock=base.replace(tzinfo=dt.UTC).isoformat(),offset=half,
                 window=[low,high],goal=False,moment=upper[2],seed=seed,budget=2+budget)
    sources = [('fold',p,[both,not first]),('gap',dict(p,offset=jump,goal=first),[gap,first]),
               ('instant',aware,[upper,False])]
    captures, = execute([sources],'-I')
    blobs = {}
    for (name,q,row),r in zip(sources,captures,strict=True):
        blob, = r['hints']
        blobs[name] = blob
        integers = 1 if name=='instant' else 2
        bits = [first,not first] if name=='fold' else [row[-1]]
        records = [number(0)]*integers+[TRUE if bit else FALSE for bit in bits]
        if payload(blob)!=len(records).to_bytes(4,'little')+b''.join(records):
            raise ValueError((name,'wrong time choices'))
        if (r['calls']!=[row]*6 or r['failures']!=[['ValueError',[str(row[-1])]]]
                or len(r['events'])!=2):
            raise ValueError((name,'unexpected wall or instant',r['calls'][:2]))
        for phase,event in zip(['generate',None],r['events']):
            args = event[2]
            if event[:2]!=[phase,'failed'] or args['bit_1'] is not row[-1] or not args['wall_1']:
                raise ValueError((name,'wrong temporal observation'))
            flags = [dict(type='boolean',value=b,was_forced=False,constraints=dict(p=0.5)) for b in bits]
            node = observed(dict(lo=0,hi=int(name=='instant')),[],[(phase,0)],[],None)['events'][0][3]
            if difference(node*integers+flags,event[3]):
                raise ValueError((name,'wrong temporal node constraints'))
        yield name,q,r

    def replay(name,q,row,hit):
        error = ['ValueError',[str(row[-1])]] if hit else ['DidNotReproduce',[]]
        return name,q,dict(calls=[row]*(1 if hit else 4),events=[],hints=[],failures=[error])

    fold = dict(p,blob=blobs['fold'])
    fixed = dict(fold,fold='later' if first else 'earlier')
    yield replay('fold-repeat',fold,[both,not first],True)
    yield replay('fold-fix',fixed,[both,first],False)
    yield replay('fold-shift',dict(fixed,goal=first),[both,first],True)
    yield replay('fold-reverse',dict(fold,offset=jump),[gap,first],False)
    skipped = dict(p,offset=jump,goal=first,blob=blobs['gap'])
    yield replay('gap-repeat',skipped,[gap,first],True)
    yield replay('gap-disallow',dict(skipped,allow=False),[],False)
    yield replay('gap-fold',dict(skipped,offset=-jump),[both],False)
    yield replay('gap-later',dict(skipped,offset=-jump,fold='later'),[later,first],True)
    utc = dict(aware,blob=blobs['instant'])
    yield replay('instant-repeat',utc,[upper,False],True)
    yield replay('instant-miss',dict(utc,offset=half-step/2),[],False)
    yield replay('instant-lower',dict(utc,offset=half-step),[lower,False],False)
    yield replay('instant-move',dict(utc,offset=half-step,moment=lower[2]),[lower,False],True)


def without_statistics(r):
    return dict(r,events=[e for e in r['events'] if e[1]!='summary' and e[3:]!=[['Hegel Statistics']]])


def machine_witness(r):
    if not r['calls'] or not r['calls'][0]['path']:
        return r
    row = r['calls'][0]
    return dict(calls=len(r['calls']),attempts=len(row['path']),accepted=row['accepted'],
                checks=len(row['checks']),suffix=row.get('suffix'),failures=r['failures'],
                event_counts=[dict(choices=len(e[3]),discarded=sum(s[-1] for s in e[4]))
                              for e in r['events']],hints=r['hints'])


def witness(r):
    # Score full traces and hash every callback. Bound large JSON examples.
    if len(r.get('events',[]))<=24:
        return r
    return dict(r,calls=len(r['calls']),events=len(r['events']),
                first_calls=r['calls'][:2],last_call=r['calls'][-1],last_event=r['events'][-1])


def execute(histories,flag):
    data = ''.join(json.dumps([p for _,p,_ in history])+'\n' for history in histories)
    proc = subprocess.run([sys.executable,flag,DRIVER],input=data,capture_output=True,text=True,check=True)
    if proc.stderr:
        raise ValueError(proc.stderr[:500])
    return [json.loads(line) for line in proc.stdout.splitlines()]


def run(law,seed,subset=None):
    rows = examples(seed,law)
    histories = [list(law(**row)) for row in rows]
    original,native = (execute(histories,flag) for flag in ('-I','-S'))
    groups = {}
    summarize = {alternatives:witness,spines:spine_witness,minima:witness,health:witness,repeat:witness,cadence:cadence_witness,attempts:machine_witness}.get(law,lambda r:r)
    verifier = {ties:verify_ties, ordinals:verify_ordinals, command:verify_command, workers:verify_workers, sources:verify_sources, civil:verify_civil, internet:verify_internet,
        alternatives:verify_alternatives, pool:verify_pool, search:verify_search, edits:verify_edits, rounding:verify_rounding,
        health:verify_health, repeat:verify_repeat, iterator:verify_iterator, scores:verify_scores,
        frontier:verify_frontier,cadence:verify_cadence,spines:verify_spines,
    }.get(law)
    for i,(history,oracle,actual) in enumerate(zip(histories,original,native,strict=True)):
        if verifier:
            verifier(history,oracle)
        for j,((name,p,expected),a,b) in enumerate(zip(history,oracle,actual,strict=True)):
            diff = None if verifier else difference(expected,a)
            if diff:
                raise ValueError((name,p,diff))
            if subset and name!=subset:
                continue
            group = groups.setdefault(name,dict(exact=0,total=0))
            group['total'] += 1
            diff = difference(a,b)
            if 'blob' not in p and (law in (spines,picks,fields,representatives) or
                                    (law==patterns and p['patterns']=='char')):
                same = not difference([a['failures'],a['calls'][-1:]],[b['failures'],b['calls'][-1:]])
                group['same_minimum'] = group.get('same_minimum',0)+int(same)
                group['same_blob'] = group.get('same_blob',0)+int(a['hints']==b['hints'])
            if law in (wire,ordinals,ties):
                same = not difference([a['calls'],a['failures']],[b['calls'],b['failures']])
                group['same_execution'] = group.get('same_execution',0)+int(same)
            if law==workers:
                group['without_rendering'] = group.get('without_rendering',0)+int(
                    not difference(worker_draws(a),worker_draws(b)))
            if law==alternatives and name in ('no-data','filter','exhaust'):
                group['same_draws'] = group.get('same_draws',0)+int(
                    not difference(a,dict(b,failures=a['failures'])))
            if law in (listeners,reentrant,wrappers):
                group['without_statistics'] = group.get('without_statistics',0)+int(
                    without_statistics(a)==without_statistics(b))
            # Empty callbacks alone cannot establish key isolation or deletion.
            missing = (law==database and name in ('isolate','empty') and not actual[1]['calls'])
            if law==persistence and name.endswith('-empty'):
                missing = not actual[j-1]['calls']
            if law==reentrant and not any(call[0]=='inner' for call in b['calls']):
                group['unreached'] = group.get('unreached',0)+1
                group.setdefault('first',dict(index=i,field=diff[0],original=a,native=b))
            elif 'unreached' in b or missing:
                group['unreached'] = group.get('unreached',0)+1
            elif diff:
                if b['failures'] and (b['failures'][0][0] in ('AttributeError','InvalidArgument','NameError')
                                      or (name.startswith('graph-') and not b['calls'])):
                    group['errors'] = group.get('errors',0)+1
                group.setdefault('first',dict(index=i,field=diff[0],original=summarize(a),native=summarize(b)))
            else:
                group['exact'] += 1
    if not groups:
        raise ValueError('unknown subset')
    digest = hashlib.sha256(json.dumps([histories,original,native],sort_keys=True).encode()).hexdigest()
    if law in (repeat,iterator):
        rows = [dict(k=row['k'],budget=row['budget']) for row in rows]
    if law in (origins,persistence,visibility,rounding,health,accounting):
        rows = [dict(k=row['k']) for row in rows]
    return dict(law=law.__name__,seed=seed,examples=rows,hegeltest=ref.h.__version__,
                libhegel=ref.h._native.version(),sha256=digest,subsets=groups)


def registry(k,seed,budget):
    def node(lo,hi,value):
        limits = dict(min_value=lo,max_value=hi,shrink_towards=0,weights=None)
        return dict(type='integer',value=value,constraints=limits,was_forced=False)

    def source(name,q,log,values,args,nodes):
        tape = canonical(tuple(n['value'] for n in nodes))
        events = [[phase,'failed',args,nodes] for phase in ('generate',None)]
        return name,q,dict(calls=[[log,values]]*6,events=events,hints=[tape],
                          failures=[['ValueError',[str(q['goal'])]]])

    def replay(name,q,log,values,hit):
        error = ['ValueError',[str(q['goal'])]] if hit else ['DidNotReproduce',[]]
        return name,q,dict(calls=[[log,values]]*(1 if hit else 4),events=[],hints=[],failures=[error])

    # A singleton consumes a choice without advancing the suffix RNG.
    hi = k+7
    tail = ref.record(dict(kind='integer',lo=0,hi=hi),seed,budget=budget)['trace'][0]['draws'][0]
    x = k+1 if tail!=k+1 else k
    p = dict(registry='outer',layers=1+(k-2)%5,value=x,hi=hi,goal=tail,
             seed=seed,budget=budget,phases=['generate'])
    full = [x,x,tail]
    old = ['old','new']
    new = ['new','new']
    step = source('outer',p,old,full,dict(outer_1=x,inner_1=x,tail_1=tail),
                   [node(x,x,x),node(0,hi,tail)])
    yield step
    q = dict(p,blob=step[2]['hints'][0])
    yield replay('outer-repeat',q,old,full,True)
    yield replay('inner-cache',dict(q,registry='inner'),['old'],[x],False)
    retries = 1+(budget%3)
    repair = dict(q,invalid=retries)
    failed = ['invalid']*retries
    yield replay('repair',repair,failed+old,full,True)
    yield replay('repair-inner',dict(repair,registry='inner'),failed+['old'],[x],False)
    yield replay('infer',dict(q,registry='infer'),old,full,True)
    for mode in ('cold','lazy'):
        fresh = dict(q,registry=mode)
        yield replay(mode,fresh,new,[x,x,x],False)
        yield replay(mode+'-shift',dict(fresh,goal=x),new,[x,x,x],True)

    # First choose the generated optional parameter. Its selector is outside
    # the required singleton domain. Both values differ from the suffix.
    inner,tail = [(0,2),(1,7),(4,5)][seed%3]
    x = 3+(k-2)%2
    p = dict(p,registry='pair-source',value=x,hi=9,seed=inner,goal=tail)
    parts = [x,x]
    nodes = [node(0,1,1),node(x,x,x),node(x,x,x),node(0,9,tail)]
    step = source('pair',p,['old','old'],[parts,tail],dict(pair_1=f'Pair{parts}',tail_1=tail),nodes)
    if budget>1:
        # The initial simplest example uses the default, yet resolves both factories.
        step[2]['calls'].insert(0,[['old','old'],[[x,-1],0]])
        step[2]['events'].insert(0,['generate','passed',dict(pair_1=f'Pair{[x,-1]}',tail_1=0),
                                    [node(0,1,0),node(x,x,x),node(0,9,0)]])
    yield step
    q = dict(p,blob=step[2]['hints'][0])
    yield replay('pair-replace',dict(q,registry='pair-replace'),['old','old'],[parts,tail],True)
    fresh = dict(q,registry='pair-fresh')
    yield replay('pair-fresh',fresh,new,[parts,x],False)
    yield replay('pair-shift',dict(fresh,goal=x),new,[parts,x],True)
    yield replay('pair-build',dict(q,registry='pair-build'),['old'],[],False)
    built = dict(q,registry='pair-build-fresh')
    yield replay('pair-default',built,['new'],[[x,-1],1],False)
    yield replay('pair-selector',dict(built,goal=1),['new'],[[x,-1],1],True)


def verify_picks(p,r,tape=None):
    # Reconstruct every callback from positions, including failed attempts
    # that never complete a selection. Confirmation repeats the first failure.
    aliases = p.get('aliases',list(range(p['picks'])))
    n = len(aliases)
    bounds = [*reversed(range(n)),p.get('limit_tail',9)]
    calls = []
    phases = []
    for phase,status,args,nodes in r['events']:
        phases.append(phase)
        choices = [node['value'] for node in nodes]
        if len(nodes)>len(bounds):
            raise ValueError('extra selection choice')
        for node,x,hi in zip(nodes,choices,bounds):
            limits = dict(min_value=0,max_value=hi,shrink_towards=0,weights=None)
            if not 0<=x<=hi or difference(dict(type='integer',value=x,constraints=limits,was_forced=False),node):
                raise ValueError('selection bounds')
        if status=='gave_up':
            if phase!='shrink' or args or not 0<len(nodes)<n:
                raise ValueError('unexpected selection interruption')
            calls.append([])
            continue
        if len(nodes)!=n+1:
            raise ValueError('missing selection choice')
        remaining = aliases.copy()
        order = [remaining.pop(i) for i in choices[:-1]]
        tail = choices[-1]
        values = [[p['value']] for _ in order]
        hit = (order[0]==p['first_alias'] and tail>=p['minimum'] if 'aliases' in p
               else [order,tail]==p['goal'])
        if status!=('failed' if hit else 'passed') or args!=dict(picked_1=values,tail_1=tail):
            raise ValueError('selection predicate or arguments')
        calls.extend([[values,order,tail]]*((6 if 'shrink' in p['phases'] else 5) if hit and phase=='generate' else 1))
    if not phases or phases[-1] is not None or phases[0]!='generate' or calls!=r['calls']:
        raise ValueError('selection callbacks')
    if 'aliases' in p:
        if ('shrink' not in phases or (n==3 and [] not in calls)
                or phases[:-1]!=sorted(phases[:-1]) or status!='failed'):
            raise ValueError('missing selection shrink attempts')
        expected = [1]+[0]*(n-1)+[1]
    else:
        expected = list(tape)
        if phases!=['generate']*(1+int(p['budget']>1))+[None]:
            raise ValueError('unexpected selection schedule')
    if (choices!=expected or r['hints']!=[canonical(tuple(expected))]
            or r['failures']!=[['ValueError',[str(expected[-1])]]]):
        raise ValueError('selection recording')


def picks(k,seed,budget):
    n = 2+(k-2)%6
    indices = list(range(n))
    # Select a nonidentity permutation with a nonzero continuation using
    # independent bounded integer draws. The first pick excludes a shorter list.
    gen = ref.g.tuples(*(ref.g.integers(0,hi) for hi in [*reversed(indices),9]))
    for inner in range(seed,seed+256):
        tape = ref.record(dict(kind='list'),inner,generator=gen,budget=1)['trace'][0]['draws'][0]
        if tape[0]==n-1 and tape[-1]:
            break
    else:
        raise ValueError('missing selection witness')
    remaining = indices.copy()
    order = [remaining.pop(i) for i in tape[:-1]]
    p = dict(picks=n,value=k,seed=inner,budget=budget,phases=['generate'],
             goal=[order,tape[-1]])
    small = dict(picks=2,value=k,seed=0,budget=1,phases=['generate','shrink'],
                 aliases=[0,1],first_alias=1,minimum=1,limit_tail=4)
    alias = dict(small,aliases=[0,1,0],budget=4+(budget-1)%17,limit_tail=1+(k-2)%5)
    tied = dict(small,seed=1,limit_tail=1)
    sources = [('permutation',p,None),('two-shrink',small,None),('alias-shrink',alias,None),
               ('equal-count',tied,None)]
    records, = execute([sources],'-I')
    for (name,q,_),r in zip(sources,records,strict=True):
        verify_picks(q,r,tape)
        yield name,q,r

    def replay(name,q,ids,tail,hit):
        if ids is None:
            row = []
        else:
            values = [[k,-1] if i==q.get('mark') else [k] for i in ids]
            row = [values,ids,tail]
        error = ['ValueError',[str(tail)]] if hit else ['DidNotReproduce',[]]
        return name,q,dict(calls=[row]*(1 if hit else 4),events=[],hints=[],failures=[error])

    q = dict(p,blob=records[0]['hints'][0])
    yield replay('repeat',q,order,tape[-1],True)
    yield replay('mark',dict(q,mark=n-1),order,tape[-1],True)
    full = dict(q,size=n,cap=n+budget)
    yield replay('sorted',full,indices,tape[-1],False)
    yield replay('sorted-hit',dict(full,goal=[indices,tape[-1]]),indices,tape[-1],True)
    yield replay('shorter',dict(q,picks=n-1),None,None,False)
    yield replay('longer',dict(q,picks=n+1),None,None,False)
    yield replay('variable',dict(q,size=n-1,cap=n),None,None,False)
    partial = sorted(order[:-1])
    fixed = dict(q,size=n-1)
    yield replay('fixed',fixed,partial,0,False)
    yield replay('fixed-hit',dict(fixed,goal=[partial,0]),partial,0,True)
    yield replay('empty',dict(q,size=0,goal=[[],n-1]),[],n-1,True)
    for prefix,source,r in [('two',small,records[1]),('alias',alias,records[2])]:
        q = dict(source,blob=r['hints'][0])
        ids = q['aliases']
        yield replay(prefix+'-repeat',q,[1,0]+ids[2:],1,True)
        yield replay(prefix+'-sorted',dict(q,size=len(ids)),ids,1,False)
        yield replay(prefix+'-first',dict(q,size=1),[1],0,False)
        yield replay(prefix+'-lower',dict(q,size=1,minimum=0),[1],0,True)
    yield replay('alias-two',dict(q,size=2,minimum=0),[0,1],0,False)


def fields(k,seed,budget):
    from tree_markers import blob, TRUE, FALSE
    depth = (k-2)%4
    reverse = bool(seed%2)
    a,b = (str(k),k) if reverse else (k,str(k))
    absent = [[a,None]]
    present = absent+[[b,None]]
    typed = [[a,k],[b,None]]
    base = dict(fields=k,wrap=depth,reverse=reverse,required=False,kind='none',nullable=0,
                both_null=True,budget=budget,seed=0,phases=['generate'])

    def source(name,q,phases):
        calls,events = [],[]
        for phase,bits in phases:
            pairs = [[a,None if q['both_null'] else k]]
            used = 1
            if bits[0]:
                used += q['nullable']
                value = k+1 if q['nullable'] and bits[1] else None
                pairs.append([b,value])
            item = {str(k):pairs[-1][1]}
            for _ in range(depth):
                item = {'child':item}
            args = dict(item_1=item)
            row = [pairs]
            if len(bits)>used:
                args['tail_1'] = bits[-1]
                row.append(bits[-1])
            status = 'gave_up' if len(row)==1 else 'failed' if row==q['goal'] else 'passed'
            nodes = [dict(type='boolean',value=v,was_forced=False,constraints=dict(p=0.5)) for v in bits]
            events.append([phase,status,args,nodes])
            count = 1
            if phase=='generate' and status=='failed':
                count = 6 if 'shrink' in q['phases'] else 5
            calls.extend([row]*count)
        tape = blob([TRUE if bit else FALSE for bit in bits])
        return name,q,dict(calls=calls,events=events,hints=[tape],failures=[['ValueError',[str(bits[-1])]]])

    def replay(name,q,row,hit):
        error = ['ValueError',[str(row[-1])]] if hit else ['DidNotReproduce',[]]
        return name,q,dict(calls=[row]*(1 if hit else 4),events=[],hints=[],failures=[error])

    off,on = [False,False],[True,False]
    null = [True,False,True]
    start = [('generate',off)] if budget>1 else []
    missing = source('absent',dict(base,goal=[absent,False]),[('generate',off),(None,off)])
    included = source('present',dict(base,goal=[present,False],seed=4),
                      start+[('generate',on),(None,on)])
    nullable = source('nullable',dict(base,goal=[typed,True],seed=4,both_null=False,
                                      kind='integer',nullable=1),start+[('generate',null),(None,null)])
    for step in (missing,included,nullable):
        yield step
    for step,here,other in [(missing,absent,present),(included,present,absent)]:
        name,p,r = step
        q = dict(p,blob=r['hints'][0])
        yield replay(name+'-repeat',q,[here,False],True)
        yield replay(name+'-flip',dict(q,goal=[other,False]),[here,False],False)

    q = dict(nullable[1],blob=nullable[2]['hints'][0])
    yield replay('nullable-repeat',q,[typed,True],True)
    yield replay('integer',dict(q,nullable=0),[],False)
    yield replay('required',dict(q,required=True),[],False)
    yield replay('required-nested',dict(q,required=True,nullable=2),[typed,True],True)
    fixed = dict(q,nullable=0,kind='none')
    yield replay('constant',fixed,[typed,False],False)
    yield replay('shift',dict(fixed,goal=[typed,False]),[typed,False],True)

    # Pinned shrink probes, including two interruptions after the dictionary.
    p = dict(base,kind='just',nullable=1,budget=32+budget-1,phases=['generate','shrink'],
             goal=[present,True])
    probes = [('generate',bits) for bits in [off,off,[False,True],null]]
    probes += [('shrink',bits) for bits in [off,[False,True],[True,False,False],
                                            [True,True],[True,True],[True,True,True]]]
    step = source('shrink',p,probes+[(None,null)])
    yield step
    q = dict(p,blob=step[2]['hints'][0])
    yield replay('shrink-repeat',q,[present,True],True)
    yield replay('omit',dict(q,omit=True),[absent,True],False)
    yield replay('omit-hit',dict(q,omit=True,goal=[absent,True]),[absent,True],True)


def representatives(k,seed,budget):
    def tagged(values):
        return [[type(v).__name__,v] for v in values]

    def model(q,tape):
        # Sample by position. Equality gates admission, but never replaces
        # the first retained object. A sample list preserves multiplicity.
        attempts = []
        row = [attempts]
        remaining = list(enumerate(q['representatives']))
        selected,nodes = [],[]
        for digit in tape:
            done = len(selected)==q.get('count',2)
            hi = q.get('high',9) if done else len(remaining)-1
            if not 0<=digit<=hi:
                break
            limits = dict(min_value=0,max_value=hi,weights=None,shrink_towards=0)
            nodes.append(dict(type='integer',value=digit,constraints=limits,was_forced=False))
            if done:
                row.append(digit)
                break
            index,x = remaining[digit]
            if not q.get('replacement'):
                del remaining[digit]
            if 'replacement' in q:
                selected.append(x)
                kind = 'list'
            else:
                allowed = type(x).__name__!=q.get('exclude') and x!=q.get('ban')
                attempts.append([index,type(x).__name__,x,allowed])
                if allowed and x not in selected:
                    selected.append(x)
                kind = 'frozenset' if q.get('freeze') else 'set'
            if len(selected)==q.get('count',2):
                row.extend([kind,tagged(selected if kind=='list' else sorted(selected))])
        return row,nodes

    def source(name,q,schedule):
        calls,events = [],[]
        for phase,tape in schedule:
            row,nodes = model(q,tape)
            args = {}
            status = 'gave_up'
            if len(row)==4:
                args = dict(members_1=[x for _,x in row[2]],suffix_1=row[3])
                hit = row[3]>=q['threshold'] if 'threshold' in q else not difference(q['goal'],row[2:])
                status = 'failed' if hit else 'passed'
            count = 1
            if phase=='generate' and status=='failed':
                count = 6 if 'shrink' in q['phases'] else 5
            calls.extend([row]*count)
            events.append([phase,status,args,nodes])
        return name,q,dict(calls=calls,events=events,hints=[canonical(tuple(tape))],
                           failures=[['ValueError',[str(row[3])]]])

    def replay(name,q,tape,hit):
        row,_ = model(q,tape)
        error = ['ValueError',[str(row[3])]] if hit else ['DidNotReproduce',[]]
        return name,q,dict(calls=[row]*(1 if hit else 4),events=[],hints=[],failures=[error])

    # Keep distinct integer hash buckets for the observed set on CPython.
    large = 2+8*(k-2)
    equal = (k-2)%2
    bit = bool(equal)
    inner,tail = [(10,4),(11,3),(23,6),(31,6),(35,9)][seed%5]
    tape = [1,0,0,tail]
    p = dict(representatives=[equal,bit,large],seed=inner,budget=budget,phases=['generate'],
             freeze=bool(seed%2),goal=[tagged([bit,large]),tail])
    start = [('generate',[0,0,0,0])] if budget>1 else []
    step = source('collision',p,start+[('generate',tape),(None,tape)])
    yield step
    q = dict(p,blob=step[2]['hints'][0])
    yield replay('repeat',q,tape,True)
    yield replay('freeze',dict(q,freeze=not p['freeze']),tape,True)
    filtered = dict(q,exclude='bool')
    yield replay('exclude',filtered,tape,False)
    yield replay('exclude-hit',dict(filtered,goal=[tagged([equal,large]),tail]),tape,True)
    yield replay('exhaust',dict(q,ban=large),tape,False)
    yield replay('extra-alias',dict(q,representatives=[equal,bit,equal,large]),tape,False)
    split = dict(q,representatives=[1-equal,bit,large],ban=large)
    yield replay('split',split,tape,False)
    yield replay('split-hit',dict(split,goal=[tagged(sorted([1-equal,bit])),0]),tape,True)
    yield replay('singleton',dict(q,count=1,goal=[tagged([bit]),0]),tape,True)
    sample = dict(q,replacement=False,count=3,goal=[tagged([bit,equal,large]),tail])
    yield replay('positions',sample,tape,True)
    yield replay('replace',dict(sample,replacement=True),tape,False)
    yield replay('replace-hit',dict(sample,replacement=True,goal=[tagged([bit,equal,equal]),tail]),tape,True)

    # Shrinking with a rejected Boolean can stop inside the set. Check each
    # candidate including the shorter path that filled it after two draws.
    zero = -0.0 if k%2==0 else 0.0
    p = dict(representatives=[False,zero,1],seed=0,budget=19+budget,high=5,
             freeze=bool(seed%2),phases=['generate','shrink'],exclude='bool',threshold=1)
    tape = [0,0,0,1]
    schedule = [('generate',list(map(int,t))) for t in ('0000','2000','110','1003')]
    schedule += [('shrink',list(map(int,t))) for t in (
        '0003','1000','0000','01','01','01','01','0001','1001','2001','0101','0002','0005','0004')]
    step = source('shrink',p,schedule+[(None,tape)])
    yield step
    q = dict(p,blob=step[2]['hints'][0])
    yield replay('zero',q,tape,True)
    yield replay('allow-bool',dict(q,exclude=None),tape,True)
    yield replay('opposite-sign',dict(q,representatives=[False,-zero,1]),tape,True)
    yield replay('zero-exhaust',dict(q,ban=1),tape,False)
    plain = dict(q,representatives=[0,1,2])
    yield replay('earlier',plain,tape,False)
    yield replay('lower',dict(plain,threshold=0),tape,True)


def wrappers(k,seed,budget):
    # Three distinct replay values. Explicit cases lie outside the domain.
    lo,mid,hi = 0,1+seed%(k-1),k
    tapes = [lo,mid,hi]
    p = dict(wrappers=[canonical((v,)) for v in tapes],hi=k,seed=seed,budget=budget,
             class_method=bool(seed%2))
    explicit = dict(a=[k+2,k+1],b=[k+1],e=[k+3,k+1])

    def step(name,*schedule,invert=False):
        q = dict(p,schedule=[list(s) for s in schedule],class_method=p['class_method']!=invert)
        calls,events,failures = [],[],[]
        stack = [mid,lo]
        for label,mode,fail in schedule:
            signature = '(key, *, fail)' if mode=='bound' else '(self, key, *, fail)'
            seen = []
            calls.append([label,signature,mode!='missing',seen])
            stats = 0
            errors = []
            if mode=='missing':
                errors.append(['TypeError',["missing a required argument: 'fail'"]])
            elif mode=='keyword':
                errors.append(['TypeError',["wrappers.<locals>.check() got multiple values for argument 'self'"]])
                stats = int(label=='d')
            elif label in explicit:
                for x in explicit[label]:
                    seen.append([True,seed,x])
                    if x in fail:
                        errors.append(['ValueError',[str(x)]])
                        break
                else:
                    stats = 1
            else:
                recordings = stack if label=='c' else [lo]
                for x in recordings:
                    stats += 1
                    seen.extend([[True,seed,x]]*(1 if x in fail else 4))
                    if x in fail:
                        errors.append(['ValueError',[str(x)]])
                if label=='c':
                    stack = [hi,mid,lo]
                if not errors:
                    errors.append(['DidNotReproduce',[]])
            events.extend([[label,'summary','Hegel Statistics']]*stats)
            if errors:
                error = errors[0] if len(errors)==1 else ['MultipleFailures',errors]
                failures.append([label,error])
        return name,q,dict(calls=calls,events=events,failures=failures,hints=[])

    stop = [k+1,k+2,k+3,k+4]
    siblings = [('a','bound',stop),('b','bound',stop),('e','bound',stop)]
    yield step('siblings',*siblings)
    yield step('reverse',*reversed(siblings),invert=True)
    yield step('fallthrough',('a','bound',[k+1]),('e','positional',[k+1]))
    yield step('explicit-pass',('a','bound',[]),('b','bound',[]),('e','bound',[]))
    yield step('precedence',('c','bound',stop),('d','bound',stop))
    yield step('insert',('c','bound',tapes),('c','bound',tapes))
    yield step('isolate',('c','bound',[lo]),('d','bound',[lo]),*siblings,('c','bound',[mid]))
    yield step('repair',('c','bound',[]),('c','bound',stop),('c','bound',[hi]),invert=True)
    yield step('restore',('c','bound',tapes),('c','bound',[]),('c','bound',tapes))
    yield step('bound',('d','bound',[lo]))
    yield step('positional',('d','positional',[lo]))
    yield step('keyword',('d','keyword',[lo]))
    yield step('missing',('d','missing',[lo]))
    yield step('explicit-keyword',('e','keyword',stop))
    yield step('retry',('d','missing',[]),('d','keyword',[]),('d','bound',[]),('d','bound',[lo]))


def dispatch(k,seed,budget):
    from mixed_campaign import payload
    from pair_replay import body
    from tree_markers import TRUE,FALSE

    def number(x,hi,forced=False):
        return dict(type='integer',value=x,was_forced=forced,
                    constraints=dict(min_value=0,max_value=hi,shrink_towards=0,weights=None))

    def flag(x,prob,forced):
        return dict(type='boolean',value=x,was_forced=forced,constraints=dict(p=prob))

    def verify(q,r,row,n,tail):
        start = 0 if tail is None else 200
        nodes = [number(start,254)]
        spans = []
        more = 1-2**-32
        for i in range(n):
            offset = len(nodes)
            nodes.extend([flag(True,more,i==0),flag(False,0.02,False),number(0,0,True),
                          flag(False,start/255,True)])
            spans.extend([[label,offset+a,offset+b,False] for label,a,b in [
                ('13628141335024534264',0,4),('3801989509734900596',1,2),('12925731602437354673',3,4)]])
        offset = len(nodes)
        nodes.append(flag(False,more,True))
        spans.append(['13628141335024534264',offset,offset+1,False])
        if tail is not None:
            nodes.append(number(tail,9))
            spans.extend([[label,offset+1,offset+2,False]
                          for label in ('12151622342271564127','4292566895643532246')])
        args = {} if tail is None else dict(tail_1=tail)
        expected = [[phase,'failed',args,nodes,spans] for phase in ('generate',None)]
        records = [body([x['value']])[4:] if x['type']=='integer' else TRUE if x['value'] else FALSE for x in nodes]
        tape, = r['hints']
        if payload(tape)!=len(nodes).to_bytes(4,'little')+b''.join(records):
            raise ValueError('machine recording')
        if (difference(expected,r['events']) or r['calls']!=[row]*6
                or r['failures']!=[['ValueError',[str(4 if tail is None else tail)]]]
                or r['trailers']!=(['Invariant verify failed:'] if tail is None else [])):
            raise ValueError((q,'machine dispatch',difference(expected,r['events']),r['calls'][:1]))

    def replay(name,q,row,error=None,trailer=None):
        return name,q,dict(calls=[row]*(1 if error else 4),events=[],hints=[],
                           failures=[error or ['DidNotReproduce',[]]],trailers=[trailer] if trailer else [])

    def fail(x):
        return ['ValueError',[str(x)]]

    n = 2+(k-2)%5
    tail = {2:8,3:1,4:1,5:3,6:4}[n]
    dual = dict(dispatch='dual',entry='class',seed=seed,budget=budget+1,limit_steps=1,visit=4)
    long = dict(dispatch='plain',entry='class',seed=0,budget=1,limit_steps=n,retry='forward',suffix=tail)
    short = dict(long,entry='built',suffix=0)
    prefix = ['init',"unknown state machine option 'bogus'"]
    many = [*range(1,n+1),['suffix',tail]]
    one = [1,['suffix',0]]
    plans = [('dual',dual,['init',1,2,3,4],1,None),
             ('class',long,prefix+['init']+many,n,tail),('built',short,prefix+one,1,0)]
    captures, = execute([[(name,q,None) for name,q,*_ in plans]],'-I')
    for (name,q,row,count,x),r in zip(plans,captures,strict=True):
        verify(q,r,row,count,x)
        yield name,q,r
    p = dict(dual,blob=captures[0]['hints'][0])
    for visit,stage in enumerate(['initial','rule','intermediate','final','repair'],1):
        trailer = 'Rule advance failed:' if visit==2 else 'Invariant verify failed:'
        yield replay(stage,dict(p,entry='test',visit=visit),['init',*range(1,min(visit,4)+1)],
                     fail(visit) if visit<=4 else None,trailer if visit<=4 else None)
    for entry in ('class','instance','built'):
        yield replay('dual-'+entry,dict(p,entry=entry),['init',1,2,3,4],fail(4),'Invariant verify failed:')
    yield replay('shadow',dict(p,dispatch='plain',visit=1),['init',1],fail(1),'Rule advance failed:')
    yield replay('rename',dict(p,dispatch='rename',visit=1),['init',1],fail(1),'Rule changed failed:')
    yield replay('remove',dict(p,dispatch='plain'),['init',1])

    q = dict(long,blob=captures[1]['hints'][0],seed=seed,budget=budget)
    yield replay('instance-retry',dict(q,entry='instance'),prefix+many,fail(tail))
    yield replay('partial',dict(q,entry='built'),prefix+[1])
    yield replay('reverse',dict(q,entry='built',retry='reverse'),prefix+many,fail(tail))
    early = dict(q,blob=captures[2]['hints'][0])
    yield replay('early',early,prefix+['init']+one)
    yield replay('early-hit',dict(early,suffix=0),prefix+['init']+one,fail(0))
    yield replay('constructor',dict(q,broken=True),['init'],['TypeError',['constructor']])
    reason = 'steps=0 must be a positive integer'
    yield replay('invalid-limit',dict(q,limit_steps=0),['init',reason,'init'],['InvalidArgument',[reason]])


def patterns(k,seed,budget):
    import re
    from mixed_campaign import payload
    from pair_replay import body
    # Latin-1 letters accepted by Unicode word matching but not ASCII.
    letter = 'éøñàÆßµ'[(k-2)%7]
    wide = chr(0x1f98a+(k-2)%16)
    token = letter+chr(65+seed%26)
    lower = token[1].lower()
    inner,plain,pattern = [(0,1,7),(1,9,5),(3,9,4),(4,7,8),(6,4,1),(8,6,4)][seed%6]
    base = dict(seed=inner,budget=budget,phases=['generate'])

    def value(s,mode,tail):
        return ['bytes',s.encode('latin1').hex(),tail] if mode=='bytes' else ['str',s,tail]

    def source(name,s,mode):
        char = mode=='char'
        tail = plain if char else pattern
        goal = value(s,mode,tail)
        q = dict(base,patterns=mode,goal=goal,**({'alphabet':s} if char else {'pattern':s}))
        intervals = ([[ord(s),ord(s)]] if char else [[0,255]] if mode=='bytes'
                     else [[0,55295],[57344,1114111]])
        limits = dict(min_size=int(char),max_size=1 if char else 65536,intervals=intervals)
        node = dict(type='string',value=s,constraints=limits,was_forced=False)
        def event(phase,x):
            suffix = dict(type='integer',value=x,was_forced=False,
                          constraints=dict(min_value=0,max_value=9,weights=None,shrink_towards=0))
            item = repr(s.encode('latin1')) if mode=='bytes' else s
            return [phase,'failed' if x==tail else 'passed',dict(item_1=item,tail_1=x),[node,suffix]]
        events = ([event('generate',0)] if budget>1 else [])+[event('generate',tail),event(None,tail)]
        calls = ([value(s,mode,0)] if budget>1 else [])+[goal]*6
        return name,q,dict(calls=calls,events=events,failures=[['ValueError',[str(tail)]]])

    plans = [source('letter',letter,'char'),source('literal',letter,'regex'),
             source('octet',letter,'bytes'),source('pair',token,'regex'),source('wide',wide,'char')]
    captures, = execute([plans],'-I')
    recordings = {}
    for (name,q,expected),r in zip(plans,captures,strict=True):
        tape, = r['hints']
        s = expected['events'][-1][3][0]['value']
        raw = b'\x02\0\0\0\x04'+len(s).to_bytes(4,'little')+s.encode('utf-32le')+body([q['goal'][-1]])[4:]
        if payload(tape)!=raw:
            raise ValueError((name,'wrong string or continuation'))
        recordings[name] = (tape,s,q['goal'][-1])
        yield name,q,dict(expected,hints=[tape])
    if recordings['literal']!=recordings['octet']:
        raise ValueError('Latin-1 recordings disagree')

    def replay(name,src,mode,match,flags=0,search=False,flip=False):
        tape,s,tail = recordings[src]
        q = dict(base,blob=tape,patterns=mode)
        if mode in ('char','text'):
            q.update(alphabet=match,length=len(s))
            accepted = set(s)<=set(match) and (mode!='char' or len(s)==1)
        else:
            q.update(pattern=match,flags=int(flags),full=not search)
            target = s
            if mode=='bytes':
                match = match.encode('latin1')
                try:
                    target = s.encode('latin1')
                except UnicodeEncodeError:
                    target = None
            check = re.search if search else re.fullmatch
            accepted = target is not None and check(match,target,flags) is not None
        row = value(s,mode,tail) if accepted else []
        q['goal'] = value(s,'str' if flip else mode,tail) if accepted else ['str',s,tail]
        hit = accepted and not flip
        error = ['ValueError',[str(tail)]] if hit else ['DidNotReproduce',[]]
        return name,q,dict(calls=[row]*(1 if hit else 4),events=[],hints=[],failures=[error])

    yield replay('letter-text','letter','text',letter)
    yield replay('literal-char','literal','char',letter)
    yield replay('octet-text','octet','text',letter)
    yield replay('wide-text','wide','text',wide)
    yield replay('wide-dot','wide','regex','.')
    yield replay('wide-byte','wide','bytes','.')
    yield replay('word','letter','regex',r'\w')
    yield replay('ascii','letter','regex',r'\w',re.ASCII)
    yield replay('byte-word','letter','bytes',r'\w')
    yield replay('byte-type','letter','bytes',r'\W',flip=True)
    yield replay('byte-hit','letter','bytes',r'\W')
    yield replay('pair-text','pair','text',token)
    yield replay('pair-char','pair','char',token)
    yield replay('pair-exclude','pair','text',letter)
    yield replay('full','pair','regex',lower,re.I)
    yield replay('case','pair','regex',lower,search=True)
    yield replay('search','pair','regex',lower,re.I,search=True)
    yield replay('search-byte','pair','bytes',lower,re.I,search=True)
    yield replay('prefix','pair','regex',r'\w'+lower,re.I)
    yield replay('prefix-ascii','pair','regex',r'\w'+lower,re.I|re.ASCII)


def ticks(k,seed,budget):
    import datetime as dt
    second = 10**6
    hour = 3600*second
    millis = 1000
    epoch = dt.datetime(1970,1,1,tzinfo=dt.UTC)
    origin = (dt.datetime(2000,1,1,tzinfo=dt.UTC)-epoch).days*86400*second
    units = dict(microseconds=1,milliseconds=millis,seconds=second,minutes=60*second,
                 quarter_hours=900*second,hours=hour)
    inner = seed%6
    tail = [4,1,1,4,7,8][inner]
    base = dict(seed=inner,budget=budget,phases=['generate'])

    def grid(mode,bounds,unit):
        width = units[unit]
        low,high = -(-bounds[0]//width),bounds[1]//width
        anchor = min(high,max(low,origin//width)) if mode=='instant' else 0
        return low-anchor,high-anchor,anchor,width

    def source(name,mode,bounds,unit):
        low,high,anchor,width = grid(mode,bounds,unit)
        if low!=high:
            raise ValueError('expected exactly one representable reading')
        x = (low+anchor)*width
        delta = dt.timedelta(microseconds=x)
        if mode=='instant':
            item = epoch+delta
        elif mode=='offset':
            item = dt.timezone(delta)
        else:
            item = delta
        q = dict(base,ticks=mode,bounds=bounds,unit=unit,goal=[x,tail])
        def node(v,a,b):
            limits = dict(min_value=a,max_value=b,weights=None,shrink_towards=0)
            return dict(type='integer',value=v,was_forced=False,constraints=limits)
        def event(phase,t):
            return [phase,'failed' if t==tail else 'passed',dict(reading_1=repr(item),tail_1=t),
                    [node(low,low,high),node(t,0,9)]]
        events = ([event('generate',0)] if budget>1 else [])+[event('generate',tail),event(None,tail)]
        calls = ([[x,0]] if budget>1 else [])+[[x,tail]]*6
        return name,q,dict(calls=calls,events=events,hints=[canonical((low,tail))],
                           failures=[['ValueError',[str(tail)]]])

    def replay(name,src,mode,bounds,unit,goal):
        _,q,r = src
        low,high,anchor,width = grid(mode,bounds,unit)
        tick = r['events'][-1][3][0]['value']
        row = [(tick+anchor)*width,tail] if low<=tick<=high else []
        hit = bool(row) and row[0]==goal
        error = ['ValueError',[str(tail)]] if hit else ['DidNotReproduce',[]]
        p = dict(q,ticks=mode,bounds=bounds,unit=unit,goal=[goal,tail],blob=r['hints'][0])
        return name,p,dict(calls=[row]*(1 if hit else 4),events=[],hints=[],failures=[error])

    slack = 1+(k-2)%999
    negative = [-2*second+slack,-slack]
    duration = source('duration','duration',negative,'seconds')
    instant = source('instant','instant',negative,'seconds')
    offset = source('offset','offset',[-hour,-hour],'hours')
    yield duration
    yield instant
    yield offset
    yield replay('signed-count',duration,'integer',[-1,-1],'microseconds',-1)
    yield replay('relative-count',instant,'integer',[0,0],'microseconds',0)
    yield replay('instant-same',instant,'instant',negative,'seconds',-second)
    yield replay('instant-cross',duration,'instant',negative,'seconds',-second)
    yield replay('duration-cross',instant,'duration',negative,'seconds',-second)
    for mode,value in [('duration',-millis),('instant',-2*millis)]:
        yield replay(mode+'-finer',duration,mode,negative,'milliseconds',-second)
        yield replay(mode+'-shift',duration,mode,negative,'milliseconds',value)
    # Slide the interval across 2000. An instant count of zero selects
    # the nearest permitted grid point, even if both bounds move.
    for name,d,target in [('before',-k,1-k),('across',0,0),('after',k,k-1)]:
        window = [origin+(d-1)*second,origin+(d+1)*second]
        yield replay(name,instant,'instant',window,'seconds',origin+target*second)
    gap = [-hour+second,-second]
    invalid = dict(offset[1],bounds=gap,blob=offset[2]['hints'][0])
    reason = 'generate_offset: no offset at granularity hours lies in [-3599, -1]'
    yield 'empty-grid',invalid,dict(calls=[[]],events=[],hints=[],failures=[['InvalidArgument',[reason]]])
    yield replay('miss-grid',offset,'offset',[gap[0],0],'hours',-hour)
    yield replay('quarter-miss',offset,'offset',gap,'quarter_hours',-hour)
    for unit in ('quarter_hours','minutes','seconds'):
        yield replay(unit,offset,'offset',gap,unit,-units[unit])

    # Odd ticks beyond the exact range of a binary64 integer.
    tick = (2**56+2*(k-2)+1)*(1 if seed%2 else -1)
    large = tick*millis
    bounds = [large-slack,large+slack]
    wide = source('wide','duration',bounds,'milliseconds')
    yield wide
    yield replay('wide-count',wide,'integer',[tick-1,tick+1],'microseconds',tick)
    yield replay('wide-fixed',wide,'duration',bounds,'microseconds',large)
    yield replay('wide-rescale',wide,'duration',[tick-1,tick+1],'microseconds',large)
    yield replay('wide-hit',wide,'duration',[tick-1,tick+1],'microseconds',tick)


def calendar(k,seed,budget):
    import datetime as dt
    inner,tail = [(0,7),(3,6),(6,5)][seed%3]
    base = dict(seed=inner,budget=budget,phases=['generate'])

    def source(name,p,first,last,limits):
        def event(phase,reading,choices):
            nodes = [dict(type='integer',value=x,was_forced=False,
                          constraints=dict(min_value=a,max_value=b,weights=None,shrink_towards=0))
                     for x,(a,b) in zip(choices,limits,strict=True)]
            args = dict(item_1=repr(reading),tail_1=choices[-1])
            return [phase,'passed' if choices[-1]==0 else 'failed',args,nodes]
        value,choices = last
        goal = [value.isoformat(),choices[-1]]
        events = [event('generate',*last),event(None,*last)]
        calls = [goal]*6
        if budget>1:
            events.insert(0,event('generate',*first))
            calls.insert(0,[first[0].isoformat(),0])
        return name,dict(p,goal=goal),dict(calls=calls,events=events,hints=[canonical(tuple(choices))],
                                           failures=[['ValueError',[str(choices[-1])]]])

    def replay(name,q,row,hit):
        error = ['ValueError',[str(row[-1])]] if hit else ['DidNotReproduce',[]]
        return name,q,dict(calls=[row]*(1 if hit else 4),events=[],hints=[],failures=[error])

    years = 4*((k-2)%20)
    day = dt.timedelta(days=1)
    for side,year,direction in [('past',1996-years,-1),('future',2000+years,1)]:
        leap = dt.date(year,2,29)
        left,right = leap-day,leap+day
        origin = min(max(dt.date(2000,1,1),left),right)
        p = dict(base,calendar='date',window=[left.isoformat(),right.isoformat()])
        step = source(side,p,(origin,[0,0]),(leap,[direction,tail]),
                      [((left-origin).days,(right-origin).days),(0,9)])
        yield step
        p = dict(step[1],blob=step[2]['hints'][0])
        if side=='future':
            future = p
        yield replay(side+'-same',p,p['goal'],True)
        q = dict(p,weekdays=[right.weekday(),left.weekday()])
        # Enumerate permitted days. Minimize first the displacement, then
        # distance to the shrink origin, independent of weekday list order.
        nearest = min([left,right],key=lambda d:(abs(d-leap),abs(d-origin)))
        row = [nearest.isoformat(),tail]
        yield replay(side+'-tie',q,row,False)
        yield replay(side+'-hit',dict(q,goal=row),row,True)
        for month,target in [(2,left),(3,right)]:
            row = [target.isoformat(),tail]
            yield replay(side+'-month-'+str(month),dict(q,months=[month],goal=row),row,True)
    reason = 'weekdays=[7] must contain ints from 0 to 6, not 7'
    yield 'invalid-day',dict(future,weekdays=[7]),dict(calls=[[]],events=[],hints=[],
                                                  failures=[['InvalidArgument',[reason]]])

    offset = 2-(k%2)
    zone = dt.timezone(dt.timedelta(hours=offset))
    late = dt.time(2,tzinfo=zone)
    time = dict(base,calendar='time',window=['00:00:01','02:00:00'],unit='hours',minutes=60*offset,
                zone='offset',seed=4)
    step = source('zoned',time,(dt.time(1,tzinfo=zone),[0,offset,0]),(late,[1,offset,8]),
                  [(0,1),(offset,offset),(0,9)])
    yield step
    t = dict(step[1],blob=step[2]['hints'][0])
    yield replay('zoned-same',t,t['goal'],True)
    yield replay('cap',dict(t,window=['00:00:01','01:00:00']),[],False)
    minute = [dt.time(0,2,tzinfo=zone).isoformat(),8]
    yield replay('minutes',dict(t,unit='minutes'),minute,False)
    yield replay('minutes-hit',dict(t,unit='minutes',goal=minute),minute,True)
    fixed = dict(t,zone='fixed')
    shifted = [late.isoformat(),offset]
    yield replay('fixed',fixed,shifted,False)
    yield replay('fixed-hit',dict(fixed,goal=shifted),shifted,True)
    yield replay('naive',dict(t,zone=None),['02:00:00',offset],False)
    # The first choice in the future date recording also picks hour two.
    yield replay('day-time',dict(fixed,blob=future['blob'],goal=[late.isoformat(),tail]),[late.isoformat(),tail],True)
    yield replay('day-zone',dict(t,blob=future['blob']),[],False)
    transferred = [future['goal'][0],offset]
    yield replay('time-day',dict(future,blob=t['blob'],goal=transferred),transferred,True)
    yield 'bad-zone',dict(t,zone='invalid'),dict(calls=[[]],events=[],hints=[],
        failures=[['InvalidArgument',['zones must generate tzinfo objects, got 7']]])
    yield replay('cap-first',dict(t,window=['00:00:01','01:00:00'],zone='invalid'),[],False)


def rendering(k,seed,budget):
    inner,x,y = [(0,7,2),(3,4,5),(4,8,5),(6,1,9)][seed%4]
    blob = canonical((x,y))
    limits = dict(min_value=0,max_value=9,weights=None,shrink_towards=0)
    def trace(mode,a,b):
        row = []
        if mode=='bare-fixed':
            row.append('entered')
        if mode in ('call','recover','quiet'):
            row.append(['show',a])
        if mode=='recover':
            return row+[['caught',str(a)],b],{},''
        row.extend([['add',a],a+k,b])
        suffix = f'tail_1 = {b}'
        if mode=='silent':
            return row,dict(draw_silent=a+k,tail_1=b),suffix
        text = f'add(SRC{a})' if mode in ('call','quiet') else str(a+k)
        return row,dict(item_1=a+k,tail_1=b),f'item_1 = {text}\n{suffix}'

    def event(mode,phase,a,b):
        _,args,text = trace(mode,a,b)
        nodes = [dict(type='integer',value=v,was_forced=False,constraints=limits) for v in (a,b)]
        return [phase,'failed' if b==y else 'passed',args,nodes,text]

    failure = [['ValueError',[str(y)]]]
    missed = [['DidNotReproduce',[]]]
    for mode in ('call','quiet','recover','map','repr','silent','nested','bare-fixed'):
        p = dict(k=k,seed=inner,budget=budget,goal=y,quiet=mode=='quiet',recover=mode=='recover',
                 rendering='call' if mode in ('quiet','recover') else mode,broken=mode not in ('call','quiet'))
        row,_,text = trace(mode,x,y)
        notes = [text] if text and not p['quiet'] else []
        calls = [row]*6
        events = [event(mode,'generate',x,y),event(mode,None,x,y)]
        if budget>1:
            calls.insert(0,trace(mode,0,0)[0])
            events.insert(0,event(mode,'generate',0,0))
        yield mode,p,dict(calls=calls,events=events,hints=[blob],failures=failure,trailers=notes+['saved'])
        q = dict(p,blob=blob)
        yield mode+'-same',q,dict(calls=[row],events=[],hints=[],failures=failure,trailers=notes)
        yield mode+'-miss',dict(q,goal=0),dict(calls=[row]*4,events=[],hints=[],failures=missed,trailers=[])

    q = dict(k=k,seed=inner,budget=budget,blob=blob,broken=True)
    yield 'interrupt',dict(q,rendering='call',goal=0),dict(
        calls=[[['show',x]]],events=[],hints=[],failures=[['LookupError',[str(x)]]],trailers=[])
    message = ('Bare() cannot print the values it draws, so tc.draw() cannot report it. '
               'Implement do_draw_and_print(tc, printer) on Bare, or make it printable with '
               '.print_with(lambda value, printer: ...) or .print_as_repr(), or draw it with '
               'tc.draw_silent() if it is not worth reporting.')
    for mode in ('bare','bare-silent','bare-outer'):
        yield mode,dict(q,rendering=mode,goal=0),dict(
            calls=[[]],events=[],hints=[],failures=[['NotPrintable',[message]]],trailers=[])


def alternative_node(value,upper):
    return dict(type='integer',value=value,was_forced=False,
                constraints=dict(min_value=0,max_value=upper,weights=None,shrink_towards=0))


def verify_alternatives(history,results):
    for (name,p,expected),actual in zip(history,results,strict=True):
        if expected is None:
            # Only the binary RNG stream and wording are left to the differential.
            n,kind,reason = ((459,'Unsatisfiable','No valid') if p.get('suppress') else
                             (50,'FailedHealthCheck','FilterTooMuch'))
            error, = actual['failures']
            if error[0]!=kind or reason not in error[1][0]:
                raise ValueError((name,error))
            digits = [e[3][0]['value'] for e in actual['events']]
            if set(digits)!={0,1}:
                raise ValueError((name,'unvisited branch'))
            events = [['generate','gave_up',{},[alternative_node(d,1)],''] for d in digits]
            expected = dict(calls=[[]]*n,events=events,hints=[],failures=[error],trailers=[])
            if len(events)!=n:
                raise ValueError((name,len(events)))
        diff = difference(expected,actual)
        if diff:
            raise ValueError((name,p,diff))


def alternatives(k,seed,budget):
    inner,index,tail = [(1,1,7),(4,2,5),(3,1,5),(9,2,3)][seed%4]
    value = k+index
    base = dict(seed=inner,k=k,budget=budget,quiet=True,goal=[value,tail])
    def event(phase,i,y):
        return [phase,'failed' if y else 'passed',dict(item_1=k+i,tail_1=y),
                [alternative_node(i,2),alternative_node(y,9)],f'item_1 = {k+i}\ntail_1 = {y}']
    def branch(v,t):
        return [['branch',v],v,t]
    calls = [branch(value,tail)]*6
    events = [event('generate',index,tail),event(None,index,tail)]
    if budget>1:
        calls.insert(0,branch(k,0))
        events.insert(0,event('generate',0,0))
    blob = canonical((index,tail))
    yield 'nested',dict(base,alternatives='nested'),dict(
        calls=calls,events=events,hints=[blob],failures=[['ValueError',[str(tail)]]],trailers=['saved'])

    def replay(name,mode,row,goal=None,invalid=None):
        p = dict(base,alternatives=mode,blob=blob)
        if goal is not None:
            p['goal'] = goal
        hit = bool(row) and row[-2:]==p['goal']
        if invalid:
            error = ['InvalidArgument',[invalid]]
        else:
            error = ['ValueError',[str(row[-1])]] if hit else ['DidNotReproduce',[]]
        return name,p,dict(calls=[row]*(1 if hit or invalid else 4),events=[],hints=[],failures=[error],trailers=[])

    selected = branch(value,tail)
    consumed = [['yield',i] for i in range(3)]+['end']
    yield replay('same','nested',selected)
    yield replay('flat','flat',selected)
    yield replay('iterator','iterator',consumed+selected)
    yield replay('deferred','deferred',['resolve']+selected)
    yield replay('miss','flat',selected,[value,0])
    single = [True]+branch(k+1,index)
    yield replay('singleton','singleton',single)
    yield replay('shift','singleton',single,[k+1,index])
    yield replay('duplicate','duplicate',branch(k if index==1 else value,tail))
    yield replay('wrapped','wrapped',[] if index==1 else selected)
    yield replay('group','group',branch(k+2,tail) if index==1 else [])
    yield replay('reject','reject',[])
    yield replay('invalid','invalid',consumed,invalid='expected a Generator but got 42 of type int')
    yield replay('empty','empty',['end'],invalid='one_of requires at least one generator')
    message = ("Unsatisfiable: unable to satisfy the test's assumptions. "
               "The test draws no data, and its only possible input was rejected.")
    yield 'no-data',dict(base,alternatives='reject'),dict(
        calls=[[]],events=[['generate','gave_up',{},[],'']],failures=[['Unsatisfiable',[message]]],
        hints=[],trailers=[])
    yield 'filter',dict(base,alternatives='filtered'),None
    yield 'exhaust',dict(base,alternatives='filtered',suppress=True),None


def addresses(k,seed,budget):
    import ipaddress
    import uuid
    from tree_markers import FALSE, TRUE, number
    from wide_replay import envelope
    base = dict(seed=seed,budget=budget,quiet=True,addresses='ip')
    def typed(obj):
        return [type(obj).__name__,str(obj),int(obj),obj.version]
    def replay(name,p,row,goal,error=None,notes=()):
        hit = len(row)>=5 and row[-3:]==goal
        exc = error or (['ValueError',[str(row[-1])]] if hit else ['DidNotReproduce',[]])
        return name,dict(p,goal=goal),dict(calls=[row]*(1 if hit or error else 4),
                                           events=[],hints=[],failures=[exc],trailers=list(notes))
    def event(phase,nil,t):
        item = uuid.UUID(int=int(not nil))
        nodes = [dict(type='boolean',value=nil,constraints=dict(p=0.1),was_forced=False)]
        if not nil:
            nodes.extend([alternative_node(0,['integer',str(2**64-1)])]*2)
        nodes.append(alternative_node(t,9))
        return [phase,'failed' if t else 'passed',dict(item_1=repr(item),tail_1=t),nodes,
                f'item_1 = {item!r}\ntail_1 = {t}']

    version = 1+(k+1)%5
    for nil,(inner,t) in [(True,[(7,8),(45,5),(52,1),(55,2)][seed%4]),(False,(301,7))]:
        mode = 'nil' if nil else 'words'
        records = [TRUE,number(t)] if nil else [FALSE,number(0),number(0),number(t)]
        blob = envelope(len(records).to_bytes(4,'little')+b''.join(records),compressed=not nil)
        row = typed(uuid.UUID(int=int(not nil)))+[t]
        p = dict(base,addresses='uuid',seed=inner,nil=True,goal=row[-3:])
        calls = [row]*6
        events = [event('generate',nil,t),event(None,nil,t)]
        if budget>1:
            calls.insert(0,typed(uuid.UUID(int=1))+[0])
            events.insert(0,event('generate',False,0))
        yield mode,p,dict(calls=calls,events=events,hints=[blob],failures=[['ValueError',[str(t)]]],trailers=['saved'])
        q = dict(p,blob=blob)
        yield replay(mode+'-same',q,row,p['goal'])
        yield replay(mode+'-miss',q,row,[int(nil),None,t])
        yield replay(mode+'-kind',dict(q,nil=False,v=version),[],p['goal'])
        q = dict(q,nil=False,v=version,prefix=True)
        masked = typed(uuid.UUID(int=(version<<76)|(1<<63)))+[t]
        yield replay(mode+'-consume',q,[nil] if nil else [nil]+masked,masked[-3:])

    yield replay('remask',dict(q,v=version%5+1),[False]+typed(
        uuid.UUID(int=((version%5+1)<<76)|(1<<63)))+[t],masked[-3:])
    yield replay('float-version',dict(q,v=1.0),[False],masked[-3:],
                 ['TypeError',["'float' object cannot be interpreted as an integer"]],["while processing 'version'"])
    yield replay('nil-version',dict(q,nil=True),[False],masked[-3:],
                 ['InvalidArgument',[f'Cannot have allow_nil=True with version={version}: the nil UUID has no version']])
    q = dict(base,blob=blob,prefix=True)
    yield replay('short-ip',dict(q,v=6),[False]+typed(ipaddress.IPv6Address(t)),[t,6,0])
    yield replay('full-network',dict(q,net='::/0'),[False]+typed(ipaddress.IPv6Address(0))+[0],[0,6,0])

    # A common integer tape routes the suffix to four different positions.
    a = 2  # special IPv4 range 100.64.0.0/10
    b,c,d = [(k+i)%10 for i in range(1,4)]
    q = dict(base,blob=canonical((0,1,a,b,c,d)))
    for name,opts,item,suffix in [
        ('either',{},ipaddress.IPv4Address(0x64400000+b),c),
        ('four',dict(v=4),ipaddress.IPv4Address(bytes([1,a,b,c])),d),
        ('six',dict(v=6),ipaddress.IPv6Address((1<<64)+a),b),
        ('pair',dict(net='0.0.0.0/31'),ipaddress.IPv4Address(0),1),
        ('object',dict(net='::/127',object=True),ipaddress.IPv6Address(0),1),
    ]:
        row = typed(item)+[suffix]
        yield replay(name,dict(q,**opts),row,row[-3:])
    yield replay('moved',dict(q,net='::2/127'),[],[2,6,1])
    yield replay('conflict',dict(q,net='::/127',object=True,v=4),[],[0,6,1],
                 ['InvalidArgument',["network=IPv6Network('::/127') is IPv6 but v=4"]])
    yield replay('host-bits',dict(q,net='::1/127'),[],[1,6,1],['ValueError',['::1/127 has host bits set']])

    # Absolute network bounds exceed both signed and unsigned 64-bit ranges.
    inner,t = [(0,7),(1,5),(3,4),(4,8)][seed%4]
    number128 = (1<<127)+k
    item = ipaddress.IPv6Address(number128)
    encoded = ['integer',str(number128)]
    node = alternative_node(encoded,encoded)
    node['constraints']['min_value'] = encoded
    def network_event(phase,y):
        return [phase,'failed' if y else 'passed',dict(item_1=repr(item),tail_1=y),
                [node,alternative_node(y,9)],f'item_1 = {item!r}\ntail_1 = {y}']
    row = typed(item)+[t]
    p = dict(base,net=f'{item}/128',seed=inner,goal=row[-3:])
    calls = [row]*6
    events = [network_event('generate',t),network_event(None,t)]
    if budget>1:
        calls.insert(0,typed(item)+[0])
        events.insert(0,network_event('generate',0))
    blob = canonical((number128,t))
    yield 'wide',p,dict(calls=calls,events=events,hints=[blob],failures=[['ValueError',[str(t)]]],trailers=['saved'])
    q = dict(p,blob=blob,object=True,net='8000::/116')
    yield replay('widen',q,row,p['goal'])
    yield replay('widen-miss',q,row,[number128-1,6,t])
    yield replay('adjacent',dict(q,net=f'{item-1}/128'),[],p['goal'])
    yield replay('wide-uuid',dict(base,blob=blob,addresses='uuid'),[],p['goal'])


def internet_blob(values):
    from pair_replay import body
    from wide_replay import envelope
    def encode(x):
        if isinstance(x,bool):
            return bytes([1,x])
        if isinstance(x,str):
            return b'\x04'+len(x).to_bytes(4,'little')+x.encode('utf-32-le')
        return body((x,))[4:]
    return envelope(len(values).to_bytes(4,'little')+b''.join(map(encode,values)),compressed=True)


def verify_internet(history,results):
    from mixed_campaign import payload
    for (name,p,expected),actual in zip(history,results,strict=True):
        # The model writes zlib and Rust writes miniz. Compare all bytes
        # after inflation here. The native differential keeps both envelopes.
        if expected['hints']:
            encoded, = actual['hints']
            if payload(encoded)!=payload(expected['hints'][0]):
                raise ValueError((name,'changed recording payload'))
            expected = dict(expected,hints=[encoded])
        diff = difference(expected,actual)
        if diff:
            raise ValueError((name,p,diff))


def internet(k,seed,budget):
    base = dict(seed=seed,budget=budget+1,quiet=True)
    def bit(x,p=0.5,forced=False):
        return dict(type='boolean',value=x,constraints=dict(p=p),was_forced=forced)
    def source(mode,limit,item,upper):
        tld = 2 if limit==4 else 3
        extend = 1-1/7
        length = alternative_node(1,63)
        length['constraints']['min_value'] = 1
        nodes = [alternative_node(0,upper)]+[bit(False)]*tld+[
            bit(True,extend,True),length,alternative_node(0,51),bit(False,extend)]
        if mode=='email':
            intervals = [[33,33],[35,39],[42,43],[45,45],[47,57],[61,61],[65,90],[94,96],[97,122],[123,126]]
            nodes.insert(0,dict(type='string',value='0',was_forced=False,
                                constraints=dict(intervals=intervals,min_size=1,max_size=64)))
        if mode=='url':
            nodes = [bit(False)]+nodes+[bit(False),bit(False,5/6),bit(False)]
        nodes.append(alternative_node(0,9))
        blob = internet_blob([n['value'] for n in nodes])
        p = dict(base,internet=mode,limit=limit,goal=[item,0])
        events = [[phase,'failed',dict(item_1=item,tail_1=0),nodes,f'item_1 = {item!r}\ntail_1 = 0']
                  for phase in ('generate',None)]
        return p,dict(calls=[[item,0]]*6,events=events,hints=[blob],failures=[['ValueError',['0']]],trailers=['saved'])

    def replay(name,p,blob,row,goal,hit):
        error = ['ValueError',[str(row[-1])]] if hit else ['DidNotReproduce',[]]
        return name,dict(p,blob=blob,goal=goal),dict(calls=[row]*(1 if hit else 4),events=[],hints=[],failures=[error],trailers=[])

    for name,mode,limit,item,upper in [
        ('short','domain',4,'a.AC',247),('domain','domain',5,'a.COM',463),
        ('email','email',255,'0@a.COM',1436),('url','url',255,'http://a.COM/',1436),
    ]:
        p,r = source(mode,limit,item,upper)
        yield name,p,r
        blob, = r['hints']
        yield replay(name+'-same',p,blob,p['goal'],p['goal'],True)
        yield replay(name+'-miss',p,blob,p['goal'],[item,1],False)

    tail = (seed+7)%10
    def domain(widths):
        records = [0,False,False,False]
        for i,width in enumerate(widths):
            records.extend([True,width,i]+[0]*(width-1))
        return records+[False]
    width = 2+(k-2)%61
    label = 'a'*width
    for name,widths,limit,text in [
        ('bare',[width],width+3,'COM'),('at-limit',[width],width+4,label+'.COM'),
        ('skip',[width,1],width+3,'b.COM'),('skip-last',[width,1],width+4,label+'.COM'),
        ('prepend',[width,1],width+6,'b.'+label+'.COM'),
    ]:
        p = dict(base,internet='domain',limit=limit,require_dot=True)
        yield replay(name,p,internet_blob(domain(widths)+[tail]),[text,tail],[],name=='bare')
    yield 'invalid',dict(base,internet='domain',limit=3,goal=[]),dict(
        calls=[[]],events=[],hints=[],failures=[['InvalidArgument',['max_length=3 must be between 4 and 255']]],trailers=[])

    size = 64-(k-2)%6
    for name,total in [('fits',254),('over',255)]:
        last = total-size-133
        blob = internet_blob(['a'*size]+domain([63,63,last])+[tail])
        email = 'a'*size+'@c'+'a'*(last-1)+'.b'+'a'*62+'.'+'a'*63+'.COM'
        assert len(email)==total
        row = [email,tail]
        yield replay(name,dict(base,internet='email'),blob,row if total==254 else [],row,total==254)
        yield replay(name+'-parts',dict(base,internet='parts',size=size),blob,row,row,True)

    p = dict(base,internet='url')
    port = 1+(k-2)%65535
    start = [True]+domain([1])+[True,port,True,'a/?',False,True]
    root = f'https://a.COM:{port}/a%2F%3F#'
    for name,fragment,bits,encoded in [
        ('literal','é?',[False,False],'%E9?'),('forced','é?',[False,True],'%E9%3F'),
        ('unsafe','é?',[True,False],'%E9?'),
    ]:
        row = [root+encoded,tail]
        yield replay(name,p,internet_blob(start+[fragment]+bits+[tail]),row,row,True)
    yield replay('short-fragment',p,internet_blob(start+['é?',False,tail]),[],row,False)


def verify_civil(history,results):
    from mixed_campaign import payload
    rows = {step:r for (step,_,_),r in zip(history,results,strict=True)}
    for name in ('zone','combined','minimum','neighbor'):
        if rows[name]['calls'][-1:]!=rows[name+'-same']['calls']:
            raise ValueError((name,'recording lost the final callback'))
    if payload(rows['minimum']['hints'][0])==payload(rows['neighbor']['hints'][0]):
        raise ValueError('adjacent magnitudes collapsed')
    for step in ('combined-reverse','combined-narrow','sign-bit'):
        if rows[step]!=rows['combined-same']:
            raise ValueError((step,'changed span or zone'))
    verify_internet(history,results)


def civil(k,seed,budget):
    units = 'years months weeks days hours minutes seconds milliseconds microseconds nanoseconds'.split()
    suffix = 'y mo w d h m s ms µs ns'.split()
    base = dict(civil=True,seed=seed,budget=budget,quiet=True)
    names = ['UTC','Europe/Paris']
    def span(**fields):
        values = [fields.get(u,0) for u in units]
        shown = ', '.join(f'{u}={v}' for u,v in zip(units,values) if v)
        mixed = min(values)<0<max(values)
        text = ' '.join((f'{v:+d}' if mixed else str(abs(v)))+s for v,s in zip(values,suffix) if v)
        return [values,f'Span({shown})',('-' if max(values)==0 else '')+text]

    def source(p,fields,zone,t):
        prefix = span(**fields) if fields else []
        nodes,args,lines = [],{},[]
        for unit in units:
            if unit not in fields:
                continue
            value = abs(fields[unit])
            encoded = ['integer',str(value)] if value>=2**63 else value
            node = alternative_node(encoded,encoded)
            node['constraints']['min_value'] = encoded
            nodes.append(node)
        if fields:
            args['span_1'] = dict(zip(units,prefix[0]))
            for unit,value in fields.items():
                if value==-2**63:
                    args['span_1'][unit] = float(value)
            lines.append('span_1 = '+prefix[1])
        def event(phase,key,y):
            choices,arguments,text = nodes.copy(),args.copy(),lines.copy()
            if key:
                limits = dict(intervals=[[0,55295],[57344,1114111]],min_size=0,max_size=max(map(len,names)))
                choices.append(dict(type='string',value=key,constraints=limits,was_forced=False))
                arguments['zone_1'] = key
                text.append(f'zone_1 = {key!r}')
            choices.append(alternative_node(y,9))
            arguments['tail_1'] = y
            text.append(f'tail_1 = {y}')
            return [phase,'failed' if y else 'passed',arguments,choices,'\n'.join(text)]
        goal = prefix+([zone] if zone else [])+[t]
        calls = [goal]*6
        events = [event('generate',zone,t),event(None,zone,t)]
        if budget>1:
            calls.insert(0,prefix+(['UTC'] if zone else [])+[0])
            events.insert(0,event('generate','UTC' if zone else None,0))
        tape = [abs(fields[u]) for u in units if u in fields]+([zone] if zone else [])+[t]
        blob = internet_blob(tape) if zone else canonical(tuple(tape))
        return dict(p,goal=goal),dict(calls=calls,events=events,hints=[blob],
                                      failures=[['ValueError',[str(t)]]],trailers=['saved'])

    def replay(name,p,row,goal=None):
        if goal is not None:
            p = dict(p,goal=goal)
        hit = row==p['goal']
        exc = ['ValueError',[str(row[-1])]] if hit else ['DidNotReproduce',[]]
        return name,p,dict(calls=[row]*(1 if hit else 4),events=[],hints=[],failures=[exc],trailers=[])

    def invalid(name,p,message):
        return name,p,dict(calls=[[]],events=[],hints=[],failures=[['InvalidArgument',[message]]],trailers=[])

    inner,t = [(0,7),(1,5),(3,4),(4,8)][seed%4]
    for name,m in [('minimum',2**63),('neighbor',2**63-1)]:
        p = dict(base,seed=inner,sign='uniform',units=[['nanoseconds',[-m]*2],['days',[-k]*2]])
        p,r = source(p,dict(days=-k,nanoseconds=-m),None,t)
        yield name,p,r
        q = dict(p,blob=r['hints'][0])
        yield replay(name+'-same',q,q['goal'])
        yield replay(name+'-signed',dict(q,sign='mixed'),[])
        q = dict(q,units=[['weeks',[k]*2]],maximum=2**63)
        row = span(weeks=k)+[m]
        yield replay(name+'-shift',q,row,row)
        yield replay(name+'-cap',dict(q,maximum=2**63-1),row if m<2**63 else row[:-1],row)

    inner,key,t = [(0,names[1],2),(3,names[0],5),(1,names[1],7),(6,names[0],9)][seed%4]
    for name,fields in [('zone',{}),('combined',dict(months=-k,days=-k-1))]:
        p = dict(base,seed=inner,names=names)
        if fields:
            p.update(sign='uniform',units=[[u,[v,v]] for u,v in reversed(fields.items())])
        p,r = source(p,fields,key,t)
        yield name,p,r
        q = dict(p,blob=r['hints'][0])
        yield replay(name+'-same',q,p['goal'])
        yield replay(name+'-reverse',dict(q,names=names[::-1],zone=True),p['goal'])
        yield replay(name+'-narrow',dict(q,names=[key],bundled=True),p['goal'])
        yield replay(name+'-omit',dict(q,names=['Etc/UTC']),p['goal'][:-2])
        yield replay(name+'-miss',q,p['goal'],p['goal'][:-1]+[0])

    positive = span(months=k,days=k+1)+[key,t]
    both = [['days',[-k-1,k+1]],['months',[-k,k]]]
    yield replay('positive',dict(q,units=[['months',[k,k]],['days',[k+1,k+1]]]),positive,positive)
    yield replay('needs-sign',dict(q,units=both),[])
    signed = dict(q,units=both,blob=internet_blob([True,k,k+1,key,t]))
    yield replay('sign-bit',signed,q['goal'])
    yield replay('extra-sign',dict(q,blob=signed['blob']),[])
    mixed = dict(q,sign='mixed',units=both,blob=internet_blob([-k,k+1,key,t]))
    row = span(months=-k,days=k+1)+[key,t]
    yield replay('mixed',mixed,row,row)
    row = span(days=-k,nanoseconds=k+1)+[key,t]
    yield replay('rename',dict(mixed,units=[['nanoseconds',[-k-1,k+1]],['days',[-k,k]]]),row,row)

    yield invalid('conflict',dict(q,units=[['months',[k,k]],['days',[-k-1]*2]]),
                  'hegel_span_spec_validate: a span draw under the uniform sign policy needs every unit '
                  f'to admit one sign, but months [{k}, {k}], days [{-k-1}, {-k-1}] admit none in common')
    yield invalid('overflow',dict(base,units=[['days',[0,2**63]]],sign='mixed'),
                  f'days=(0, {2**63}) must be within the 64-bit signed range')
    yield invalid('scalar',dict(base,names='UTC'),"names='UTC' must be an iterable of IANA time zone names")
    yield invalid('links',dict(base,names=names,links=False),
                  'allow_links and allow_legacy choose among all the names of the source: '
                  'they do not apply to an explicit names list, so pass one or the other')


def verify_sources(history,results):
    rows = {step:r for (step,_,_),r in zip(history,results,strict=True)}
    for name in ('key','stamp'):
        if rows[name+'-same']!=rows[name+'-override']:
            raise ValueError((name,'explicit override lost the original data'))
    if rows['repair']!=rows['stamp-same']:
        raise ValueError('late zone data did not recover the recorded instant')
    for name in ('links-include','links-explicit','extended-a'):
        if rows[name]!=rows['links-old']:
            raise ValueError((name,'same key replay diverged'))
    verify_internet(history,results)


def sources(k,seed,budget):
    inner,tail,key_tail = [(0,7,2),(1,5,7),(3,4,5),(4,8,5)][seed%4]
    hour = 1+(k-1)%23
    version = f'local-{k}'
    base = dict(seed=inner,budget=budget,quiet=True,version=version,hour=hour)
    restored = [True,True]

    def replay(name,p,row,error=None):
        hit = row==p['goal']
        exc = (['InvalidArgument',[error]] if error else
               ['ValueError',[str(row[-1])]] if hit else ['DidNotReproduce',[]])
        return name,p,dict(calls=[row]*(1 if hit or error else 4),events=[],hints=[],failures=[exc],trailers=[])

    for name in ('identity','invalid','version','key','stamp'):
        t = key_tail if name=='key' else tail
        prefix = [True]
        nodes,args,text = [],{},''
        options = dict(sources=name)
        if name in ('key','stamp'):
            options = dict(sources='before',stamp=name=='stamp')
        if name=='key':
            prefix.append('UTC')
            args['item_1'] = 'UTC'
            text = "item_1 = 'UTC'\n"
            limits = dict(intervals=[[0,55295],[57344,1114111]],min_size=0,max_size=3)
            nodes.append(dict(type='string',value='UTC',constraints=limits,was_forced=False))
        elif name=='stamp':
            prefix.append(f'2000-01-01T{hour:02}:00:00+00:00')
            args['item_1'] = f"datetime.datetime(2000, 1, 1, {hour}, 0, tzinfo=zoneinfo.ZoneInfo(key='UTC'))"
            text = "item_1 = "+args['item_1'].replace(', ',',\n'+' '*18)+'\n'
            nodes.extend([alternative_node(0,0)]*2)
        else:
            if name=='invalid':
                prefix.append('source=None must be a ZoneSource')
            prefix.append(version)
            if name=='version':
                prefix.append('2026e')
        prefix.append(restored)
        def event(phase,y):
            return [phase,'failed' if y else 'passed',dict(args,tail_1=y),
                    nodes+[alternative_node(y,9)],text+f'tail_1 = {y}']
        row = prefix+[t]
        p = dict(base,**options,goal=row)
        calls,events = [row]*6,[event('generate',t),event(None,t)]
        if budget>1:
            calls.insert(0,prefix+[0])
            events.insert(0,event('generate',0))
        blob = internet_blob(['UTC',t]) if name=='key' else canonical((0,0,t) if name=='stamp' else (t,))
        yield name,p,dict(calls=calls,events=events,hints=[blob],failures=[['ValueError',[str(t)]]],trailers=['saved'])
        q = dict(p,blob=blob)
        yield replay(name+'-same',q,row)
        yield replay(name+'-miss',dict(q,goal=prefix+[0]),row)
        if name not in ('key','stamp'):
            continue
        yield replay(name+'-override',dict(q,sources='override'),row)
        message = ('hegel_timezone_spec_validate: unknown time zone "UTC"; names are matched exactly as '
                   'the zone source spells them (the bundled database as IANA does), plus Etc/Unknown'
                   if name=='key' else
                   "zones generated zoneinfo.ZoneInfo(key='UTC'), but ZoneSource() has no time zone "
                   "named 'UTC'; pass the zone source that has it as source= to zoned_datetimes()")
        yield replay(name+'-empty',dict(q,sources='after'),[True,restored],message)
        caught = [True,True,[False,True]] if name=='stamp' else [True,restored]
        yield replay(name+'-restore',dict(q,sources='restore'),caught,message)
        if name=='stamp':
            yield replay('naive',dict(q,naive=True),[True,restored],
                         'zones=just(None) generated None, but from zoned_datetimes() every datetime needs a tzinfo')
            yield replay('repair',dict(q,sources='repair'),row)

    for key in ('Test/A','Test/B','Test/C'):
        row = [True,True,key,restored,tail]
        for mode,allowed in [('snapshot',{'Test/B'}),('extended',{'Test/A','Test/B'}),('replacement',{'Test/C'})]:
            p = dict(base,sources=mode,blob=internet_blob([key,tail]),goal=row)
            yield replay(mode+'-'+key[-1].lower(),p,row if key in allowed else [True,True,restored])

    row = [True,True,'Test/A',restored,tail]
    for select in ('old','exclude','include','explicit'):
        p = dict(base,sources='links',select=select,blob=internet_blob(['Test/A',tail]),goal=row)
        yield replay('links-'+select,p,[True,True,restored] if select=='exclude' else row)


def worker_draws(result):
    return dict(result,events=[e[:-1] for e in result['events']],trailers=[])


def worker_blob(left,right,tail):
    from pair_replay import body
    from wide_replay import envelope
    return envelope(b'\x03\0\0\0\x05'+body(left)+b'\x05'+body(right)+body([tail])[4:],compressed=True)


def verify_workers(history,results):
    rows = {name:r for (name,_,_),r in zip(history,results,strict=True)}
    for name in ('shared','ordinary','marked','unmarked'):
        if rows[name]['calls'][-1:]!=rows[name+'-same']['calls']:
            raise ValueError((name,'lost the final callback'))
    if rows['ordinary']!=rows['shared']:
        raise ValueError('serialized pool kinds disagree')
    if rows['marked']['hints']!=rows['unmarked']['hints']:
        raise ValueError('worker labels changed the tape')
    verify_internet(history,results)


def workers(k,seed,budget):
    # Select a scalar stream that exercises each combination of first
    # reader and consumer, including replay of an already removed id.
    inner,a,b,tail,right,left = [
        (0,0,1,4,2,3),(1,0,0,1,1,9),(2,1,0,1,1,4),(10,1,1,4,1,4)
    ][seed%4]
    base = dict(seed=inner,budget=budget)
    items = [k,k+1]
    def child(nodes,labels):
        spans = [[label,i,i+1,False] for i,group in enumerate(labels) for label in group]
        return dict(type='clone',value=nodes,constraints=dict(spans=spans),was_forced=False)

    def source(name,p,initial,last,blob):
        row,args,nodes,text = last
        calls = [row]*6
        events = [[phase,'failed',args,nodes,text] for phase in ('generate',None)]
        if budget>1:
            calls.insert(0,initial[0])
            events.insert(0,['generate','passed',*initial[1:]])
        goal = row
        yield name,dict(p,goal=goal),dict(calls=calls,events=events,hints=[blob],
                                        failures=[['ValueError',[str(row[-1])]]],trailers=[text,'saved'])
        yield replay(name+'-same',dict(p,blob=blob),row,text)

    def replay(name,p,row,text='',miss=False,goal=None):
        error = ['DidNotReproduce',[]] if miss else ['ValueError',[str(row[-1])]]
        return name,dict(p,goal=goal if miss else row),dict(calls=[row]*(4 if miss else 1),events=[],
            hints=[],failures=[error],trailers=[text] if text and not miss else [])

    def changes(i,j,t):
        row = [[items[i],2,False],[items[j],1,False],[items[1-j],0,True],t]
        args = dict(x_1=items[i],x_2=items[j],x_3=items[1-j],tail_1=t)
        text = '\n'.join(f'{name} = {args[name]}' for name in ('x_1','x_3','x_2','tail_1'))
        add = ['12747873710313776464']
        take = ['492321035988792017','10119267611688507634']
        look = ['9193352034248264578','10119267611688507634']
        nodes = [child([alternative_node(0,1),alternative_node(i,2),alternative_node(1-j,2)],[add,look,take]),
                 child([alternative_node(1,2),alternative_node(j,2)],[add,take]),alternative_node(t,9)]
        return row,args,nodes,text

    tape = worker_blob([0,a,1-b],[1,b],tail)
    last = changes(a,b,tail)
    for name,kind in [('ordinary','serial'),('shared','shared')]:
        p = dict(base,workers=kind,items=items,schedule='rCc')
        yield from source(name,p,changes(0,0,0),last,tape)
    q = dict(p,blob=tape,quiet=True)
    x,y,z,_ = last[0]
    yield replay('reverse',dict(q,schedule='Crc'),[y,[items[1-b],1,False],z,tail])
    yield replay('early-empty',dict(q,schedule='cCc'),[[items[a],1,False],[items[1-a],0,True]],miss=True,goal=last[0])
    yield replay('child-short',dict(q,schedule='rCC'),[x,y],miss=True,goal=last[0])
    yield replay('extra',dict(q,schedule='rCcc'),[x,y,z],miss=True,goal=last[0])
    remain = [x,[items[b],2,False],[items[1-b],1,False],tail]
    yield replay('retain',dict(q,schedule='rRc'),remain)
    yield replay('retain-miss',dict(q,schedule='rRc'),remain,miss=True,goal=last[0])
    tried = [items[a],items[1-a]]
    q = dict(q,blob=worker_blob([0,a,1-a],[1,b,0,1],tail),schedule='RCC')
    restored = [tried,2,[items[b],2,False],[k,1,False],[k+1,0,True],tail]
    yield replay('caught',dict(q,filter='error'),restored)
    yield replay('accepted',dict(q,filter='take',schedule='RC'),
                 [tried,1,[items[a],1,False],[items[a],0,True],tail])
    yield replay('exhaust',dict(q,filter='reject'),[tried],miss=True,goal=last[0])

    def digits(p,l,r,t):
        values = dict(L=l,R=r,P=t)
        order = p['schedule']
        labels = [['12151622342271564127','4292566895643532246']]
        nodes = [child([alternative_node(v,9)],labels) for v in (l,r)]+[alternative_node(t,9)]
        args = {f'x_{i}':values[key] for i,key in enumerate(order,1)}
        lines = []
        for key,index in [('L',None),('R',p.get('index')),('P',p.get('next'))]:
            tag = '' if index is None else f'[worker {index}] '
            if p.get('notes'):
                lines.append(tag+key)
            lines.append(f'{tag}x_{order.index(key)+1} = {values[key]}')
        row = list(args.values())
        if 'bad' in p or p.get('invalid'):
            row.insert(0,f"index={p.get('bad',True)!r} must be a non-negative integer")
        return row,args,nodes,'\n'.join(lines)

    tape = worker_blob([left],[right],tail)
    plain = dict(base,workers='digits',schedule='PRL',notes=True)
    marked = dict(plain,index=k,next=k+1)
    for name,p in [('unmarked',plain),('marked',marked)]:
        yield from source(name,p,digits(p,0,0,0),digits(p,left,right,tail),tape)
    for name,p in [('reverse-notes',dict(marked,schedule='LRP')),
                   ('maximum',dict(marked,schedule='LRP',index=2**63-1,invalid=True)),
                   ('renumber',dict(marked,schedule='RLP',next=0)),
                   ('negative',dict(plain,bad=-1)),('overflow',dict(plain,bad=2**63)),
                   ('no-notes',dict(plain,notes=False))]:
        row,_,_,text = digits(p,left,right,tail)
        yield replay(name,dict(p,blob=tape),row,text)
    yield replay('label-miss',dict(marked,blob=tape),[tail,right,left],miss=True,goal=[tail,right,left+1])


def verify_command(history,results):
    for (name,p,expected),actual in zip(history,results,strict=True):
        if expected['output']:
            # Independently check the usage contract and option-specific
            # error. The exact differential also checks the whole synopsis.
            text = actual['output']
            if not (text.startswith('usage: python_history.py ') and '--failure-blob BLOB' in text
                    and text.endswith('python_history.py: error: '+expected['output']+'\n')):
                raise ValueError((name,text))
            expected = dict(expected,output=text)
        diff = difference(expected,actual)
        if diff:
            raise ValueError((name,p,diff))


def command(k,seed,budget):
    inner,x,other,y = [(0,7,1,5),(3,4,4,8),(5,3,6,1),(1,5,0,7)][seed%4]
    a,b = canonical((x,)),canonical((y,))
    base = dict(command=True,k=k,seed=inner,budget=budget,fail=[k+x,k+y],argv=[])
    def draw(d,style):
        row = [['add',d]]
        if style=='call':
            row.insert(0,['show',d])
            shown = f'add([{d}, {k}])'
        elif style=='outer':
            row.append(['show',d+k])
            shown = str([d+k,k])
        else:
            shown = str(d+k)
        return row+[k+d],'item_1 = '+shown
    def result(calls,failures,events=None,hints=None,output=''):
        return dict(calls=calls,failures=failures,events=events or [],hints=hints or [],output=output,stdout='')
    def generated(d,hit=True,print_blob=True):
        row,text = draw(d,'call')
        blob = canonical((d,))
        events = [[phase,'failed' if hit else 'passed',dict(item_1=k+d),[alternative_node(d,9)],text]
                  for phase in (['generate',None] if hit else ['generate'])]
        notes = [text]+(['rerun with: --failure-blob '+blob] if print_blob else [])
        return result([row]*(6 if hit else 1),[['ValueError',[str(k+d)],notes]] if hit else [],
                      events,[blob] if hit and print_blob else [])
    def replay(digits,fail,style='call',suggestion='stop passing --failure-blob'):
        calls,errors = [],[]
        for d in digits:
            row,text = draw(d,style)
            hit = k+d in fail
            calls.extend([row]*(1 if hit else 4))
            if hit:
                errors.append(['ValueError',[str(k+d)],[text]])
        if len(errors)>1:
            message = f'Property-based test failed with {len(errors)} distinct failures.'
            errors = [['_MultipleExceptions',message,errors]]
        if not errors:
            if len(digits)==1:
                message = ('the supplied failure blob did not reproduce a failure. The failure may have '
                           'been fixed, or, for a nondeterministic blob, it may not have recurred within '
                           'the replay budget (a bug failing 10% of the time escapes it about 5% of the time). '
                           f'Re-run to retry, or {suggestion} once the failure is fixed.')
            else:
                message = (f'none of the {len(digits)} supplied failure blobs reproduced a failure. '
                           'The failures may have been fixed, or, for nondeterministic blobs, they may not '
                           f'have recurred within the replay budget. Re-run to retry, or {suggestion} '
                           'once the failures are fixed.')
            errors = [['DidNotReproduce',[message],[]]]
        return result(calls,errors)

    yield 'default',base,generated(x)
    yield 'pass',dict(base,fail=[]),generated(x,False)
    for name,argv,d in [('seed',['--seed',str(other)],y),
                        ('last',['--seed',str(other),f'--seed={inner}'],x),
                        ('hide',['--print-blob','false'],x)]:
        yield name,dict(base,argv=argv,retry=True),dict(generated(d,print_blob=name!='hide'),retry=generated(x))
    cli = dict(base,argv=['--failure-blob',a])
    for style in ('call','outer','plain'):
        p = dict(cli,outer=style=='outer',plain=style=='plain')
        yield style,p,replay([x],p['fail'],style)
    yield 'fixed',dict(cli,fail=[]),replay([x],[])
    invalid = result([[]],[['InvalidArgument',['print_as_call is only available on a mapped generator'],[]]])
    yield 'unmapped',dict(base,raw=True),invalid
    yield 'unmapped-replay',dict(cli,raw=True),invalid

    pair = dict(base,decorators=[a],argv=['--failure-blob',b],retry=True)
    for name,fail in [('both',base['fail']),('first',[k+x]),('second',[k+y]),('neither',[])]:
        expected = replay([x,y],fail,suggestion='remove the decorator and stop passing --failure-blob')
        yield name,dict(pair,fail=fail),dict(expected,retry=replay([x],fail,suggestion='remove the decorator'))
    for name,decorators,argv,digits in [
        ('duplicate',[a],cli['argv'],[x,x]),
        ('last-blob',[a],cli['argv']+pair['argv'],[x,y]),
        ('stack',[b,a],pair['argv'],[x,y,y]),
        ('override',[a],['--seed',str(other),'--report-multiple-failures','false']+pair['argv'],[x,y]),
    ]:
        yield name,dict(base,decorators=decorators,argv=argv),replay(digits,base['fail'])
    for name,flag,value,error in [
        ('bad-seed','--seed','wrong','--seed: `seed` expects an integer or "none", got "wrong"'),
        ('budget','--test-cases',str(budget),f'unrecognized arguments: --test-cases {budget}'),
        ('abbreviation','--se',str(inner),f'unrecognized arguments: --se {inner}'),
    ]:
        expected = result([],[['SystemExit',['2'],[]]],output=error)
        yield name,dict(pair,argv=pair['argv']+[flag,value]),dict(expected,retry=replay([x],base['fail']))


def layout(k,seed,budget):
    from tree_markers import TRUE,FALSE,blob
    inner,misses,tail = [(0,1,False),(1,2,False),(2,2,True),(3,1,True)][seed%4]
    bits = [False]*misses+[True,tail]
    def tape(xs):
        return blob([TRUE if x else FALSE for x in xs])
    def nodes(xs):
        return [dict(type='boolean',constraints=dict(p=0.5),value=x,was_forced=False) for x in xs]
    padding = 'a'*((k-2)%16)
    width = 9+len(padding)
    p = dict(seed=inner,budget=budget,quiet=True,layout='commit',width=width,
             padding=padding,depth=1+(k-2)%3)
    def observed(q):
        n = 0 if q.get('first') else misses
        value = bits[n]
        flat = f'({value}, {n}{padding})'
        text = flat if len(flat)<=q['width'] else flat.replace(', ', ',\n ')
        commit = q['layout']=='commit'
        if not commit:
            text = ''
        return bits[:n+1]+[[False]*n+[commit],text,[False]*(n+2),text,bits[n+1]]
    row = observed(p)
    p['goal'] = [True,row[-2],tail]
    skips = int(budget>1)+int(inner==0)
    rejected = [False]*3
    events = [['generate','gave_up',{},nodes(rejected),'']]*skips
    events += [[phase,'failed',dict(tail_1=tail),nodes(bits),f'tail_1 = {tail}']
               for phase in ('generate',None)]
    def failure(x):
        return [['ValueError',[str(x)]]]
    yield 'generate',p,dict(calls=[rejected]*skips+[row]*6,events=events,
                            hints=[tape(bits)],failures=failure(tail),trailers=['saved'])
    def replay(name,restore=False,**changes):
        q = dict(p,blob=tape(bits),**changes)
        call = observed(q)
        goal = [False if q.get('first') else True,call[-2],call[-1]]
        if restore:
            q['goal'] = goal
        hit = q['goal']==goal
        yield name,q,dict(calls=[call]*(1 if hit else 4),events=[],hints=[],trailers=[],
                          failures=failure(call[-1]) if hit else [['DidNotReproduce',[]]])
    yield from replay('replay')
    yield from replay('direct',depth=0)
    yield from replay('direct-early',depth=0,late=False)
    yield from replay('descendant-early',late=False)
    for name,changes in [('abort',dict(layout='abort')),('wrap',dict(width=width-1)),
                         ('accept-first',dict(first=True))]:
        yield from replay(name+'-changed',**changes)
        yield from replay(name+'-restored',True,**changes)
    yield from replay('first-fit',True,first=True,width=width+1)
    yield from replay('first-early',True,first=True,width=width+1,late=False)
    for name,xs,partial in [('missing-tail',bits[:-1],row[:-1]),('exhaust',rejected,rejected)]:
        yield name,dict(p,blob=tape(xs)),dict(calls=[partial]*4,events=[],hints=[],trailers=[],
                                              failures=[['DidNotReproduce',[]]])


def profiles(k,seed,budget):
    inner,x,other,y = [(0,7,1,5),(3,4,4,8),(5,3,6,1),(1,5,0,7)][seed%4]
    base = dict(profiles=True,label=f'v{k}=',seed=inner,other=other,budget=budget,
                fail=sorted({0,x,y}))
    old = x if budget==1 else 0
    saved,updated,child = [inner,budget],[other,1],[inner,budget+1]
    def text(d):
        return 'item_1 = '+base['label']+str(d)
    def generate(d,cli=False):
        recording = canonical((d,))
        note = ('rerun with: --failure-blob '+recording if cli else
                'To reproduce this failure, add this decorator below @hegel.test:\n'
                f'    @hegel.reproduce_failure("{recording}")')
        events = [[phase,'failed',dict(item_1=d),[alternative_node(d,9)],text(d)]
                  for phase in ('generate',None)]
        return [[d]*6,events,[['ValueError',[str(d)],[text(d),note]]],[d]*6]
    def step(name,result,problem=None,**options):
        q = dict(base,**options)
        state = [saved,updated,child,child if q.get('action')=='switch' else updated]
        return name,q,dict(initial=generate(old) if q.get('twice') else None,state=state,
                           problems=[['InvalidArgument',problem]] if problem else [],calls=result[0],events=result[1],
                           failures=result[2],prints=result[3],reset=True)
    yield step('live',generate(y),twice=True)
    yield step('snapshot',generate(old),twice=True,fixed=True)
    yield step('seed-field',generate(x),twice=True,override=True)
    yield step('inherited',generate(0),twice=True,action='switch')
    yield step('invalid',generate(y),'test_cases=-1 must be non-negative',action='invalid')
    yield step('unknown',generate(y),'hegel_settings_new_for_profile: unknown settings profile '
               '"absent"; known profiles: base, ci, derived, development, source, workload',action='unknown')
    yield step('cli-child',generate(x,True),cli='derived')
    yield step('cli-source',generate(y,True),cli='source')
    yield step('cli-fixed',generate(x,True),cli='source',fixed=True)
    disabled = dict(phases=[],verbosity='quiet')
    yield step('disabled',[[],[],[],[]],changes=disabled)
    tape = canonical((old,))
    message = ('reproduce_failure: the supplied failure blob did not reproduce a failure. The failure may have '
               'been fixed, or, for a nondeterministic blob, it may not have recurred within '
               'the replay budget (a bug failing 10% of the time escapes it about 5% of the time). '
               'Re-run to retry, or remove the decorator once the failure is fixed.')
    for name,opts,loud in [('quiet',{},False),('fixed',dict(fixed=True),True),
                           ('child',dict(action='switch'),True)]:
        hit = [[old],[],[['ValueError',[str(old)],[text(old)] if loud else []]],[old]]
        miss = [[old]*4,[],[['DidNotReproduce',[message],[]]],[old]*4]
        yield step(name+'-replay',hit,changes=disabled,blob=tape,**opts)
        yield step(name+'-changed',miss,changes=disabled,blob=tape,fail=[y],**opts)


def journal(k,seed,budget):
    """A callback observes the prefix on disk before its own row is appended."""
    hi = k+7
    raw = ref.record(dict(kind='integer',lo=0,hi=hi),seed,budget=budget)
    x = raw['trace'][0]['draws'][0]
    tape = canonical((x,))
    for mode in ('both','reverse','enable','disable','alone','parent','joined','default','literal','empty'):
        p = dict(journal=mode,seed=seed,budget=budget,hi=hi,tape=tape)
        events, totals, stored, titles, calls = [], [], [], [], []
        listener = mode not in ('alone','parent')
        for name in ('record','again','hit','repair'):
            disk = (mode,name) not in (('enable','record'),('disable','again'))
            generated = name in ('record','again')
            visible = (name=='record') != (mode=='reverse')
            calls.extend([[name,x]]*(6 if generated else 4 if name=='repair' else 1))
            if generated:
                for phase in (['generate',None] if visible else [None]):
                    if listener:
                        events.append([name,'test_case',len(stored),len(titles)])
                    if disk:
                        stored.append([name,phase,{'é-'+name:''},tape])
            if listener:
                events.append([name,'info',len(stored),len(titles)])
            if disk:
                titles.append([name,'Hegel Statistics'])
            totals.append([len(stored),len(titles),listener==disk,int(disk)])
        yield mode,p,dict(calls=calls,hints=[tape,tape],events=events,totals=totals,
                          failures=[['ValueError',[str(x)]]]*3+[['DidNotReproduce',[]]],
                          stored=stored,titles=titles,dates=True)


def ties(k,seed,budget):
    bound = (4,7,9,15,100)[(k-2)%5]
    goal = 1+budget%(7 if bound==100 else min(3,bound-2))
    p = dict(wire=True,ordinals=True,lo=-bound,hi=bound,goal=goal,checks=1,
             label='x=',seed=(0,4,7)[seed%3],budget=budget+1,disk=False,
             observe=['generate','shrink'],signed='both')
    inner = 30 if bound==100 else (3,5,11)[seed%3]
    plain = ref.record(dict(kind='integer',lo=-bound,hi=bound),inner,budget=2)
    first = plain['trace'][1]['draws'][0]
    for index,(name,q) in enumerate([('probe',p),('cached',dict(p,goal=-first,seed=inner))]):
        yield name,q,None
        for side in ('negative','positive'):
            for opposite in (False,True):
                source = 'opposite' if opposite else 'winner'
                yield f'{name}-{source}-{side}',dict(q,recording=index*5,opposite=opposite,signed=side),None


def verify_ties(history,outputs):
    for (name,p,_),out in zip(history,outputs,strict=True):
        goal = p['goal']
        if 'recording' in p:
            value = -goal if p['opposite'] else goal
            hit = (p['signed']=='negative')==p['opposite']
            error = ['ValueError',[value]] if hit else ['DidNotReproduce',[]]
            if out!=dict(calls=[value]*(1 if hit else 4),events=[],hints=[],opposite=[],failures=[error]):
                raise ValueError('signed predicate reversal')
            continue
        calls,events = out['calls'],out['events']
        start = calls[1]
        cached = name=='cached'
        if (calls[:7]!=[0]+[start]*6 or (start!=-goal if cached else start<=goal)
                or calls[7:-1]!=[e[0] for e in events] or calls[-1]!=goal
                or out['hints']!=[canonical((goal,))] or out['opposite']!=[canonical((-goal,))]
                or out['failures']!=[['ValueError',[goal]]]):
            raise ValueError('signed minimum or recording')
        best = start
        previous = (0,0)
        for x,status,s in events:
            fails = abs(x)>=goal
            adopted = fails and (abs(x),x<0)<(abs(best),best<0)
            key = (s['invocation'],s['candidate'])
            if (key<=previous or s['accepted'] is not adopted or status!=('failed' if fails else 'passed')
                    or s['misaligned'] or s['sweep']!='fast'):
                raise ValueError('signed verdict')
            previous = key
            if adopted:
                best = x
        if cached and not any(x==goal and s['pass']=='swap_integer_sign' and s['candidate']==2
                              for x,_,s in events):
            raise ValueError('missing sign swap')
        probes = [(x,s['candidate']) for x,_,s in events if s['kind']=='probe']
        expected = [] if cached else [(-goal,1)]
        if best!=goal or probes!=expected+[(p['lo'],2)]:
            raise ValueError('cached or visible opposite probe')


def ordinals(k,seed,budget):
    width = (99,127)[k%2]
    base = dict(wire=True,ordinals=True,lo=10,hi=10+width,goal=23,checks=1,
                label='x=',seed=seed%3,budget=budget+1,disk=False,observe=['shrink'])
    yield 'search',base,None
    yield 'changed',dict(base,recording=0,goal=24),None
    yield 'raised',dict(base,goal=24),None
    yield 'restored',dict(base,recording=0),None
    yield 'relocated',dict(base,lo=110+k,hi=110+k+width,goal=123+k),None
    delta = 1+k%99
    yield 'translated',dict(base,lo=10+delta,hi=10+width+delta,goal=23+delta),None
    yield 'reset',base,None


def verify_ordinals(history,outputs):
    for (name,p,_),out in zip(history,outputs,strict=True):
        goal,lo = p['goal'],p['lo']
        if 'recording' in p:
            hit = goal==23
            if out!=dict(calls=[23]*(1 if hit else 4),events=[],hints=[],
                         failures=[['ValueError',[23]] if hit else ['DidNotReproduce',[]]]):
                raise ValueError('changed or restored replay')
            continue
        calls = out['calls']
        plain = ref.record(dict(kind='integer',lo=lo,hi=p['hi']),p['seed'],budget=2)
        if (calls[:2]!=[e['draws'][0] for e in plain['trace']]
                or out['failures']!=[['ValueError',[goal]]] or out['hints']!=[canonical((goal,))]
                or calls[0]!=lo or calls[1]<=goal or calls[1:7]!=[calls[1]]*6
                or calls[-1]!=goal or calls[7:-1]!=[e[0] for e in out['events']]):
            raise ValueError('shrink execution or minimum')
        best = calls[1]
        previous = (0,0)
        gap = probe = False
        for x,status,s in out['events']:
            key = s['invocation'],s['candidate']
            if (key<=previous or min(key)<1 or s['misaligned'] or s['sweep']!='fast'
                    or not lo<=x<=p['hi'] or status!=('failed' if x>=goal else 'passed')
                    or s['accepted'] is not (goal<=x<best)):
                raise ValueError('candidate order or verdict')
            if s['accepted']:
                best = x
            if key[0]==previous[0] and key[1]>previous[1]+1 and s['pass']=='binary_search_integer_towards_zero':
                gap = True
            if s['kind']=='probe' and x==p['hi'] and not s['accepted']:
                probe = True
            previous = key
        first = out['events'][0][2]
        binary = [s for _,_,s in out['events'] if s['invocation']==34]
        # Relocation can change the initial draw. In particular, offset 53
        # emits 2 through 16 without another gap inside this invocation.
        if (not binary or binary[0]['candidate']!=2 or binary[0]['pass']!='binary_search_integer_towards_zero'
                or (not gap and name!='relocated') or not probe or best!=goal or first['pass']!='try_trivial_spans'
                or (first['invocation'],first['candidate'])!=(10,1)):
            raise ValueError('unreached cache gap, probe or reset')
        relative = ([x-lo for x in calls],[[x-lo,status,s] for x,status,s in out['events']])
        if name=='search':
            baseline = relative
        elif name in ('translated','reset') and relative!=baseline:
            raise ValueError('translation or invocation reset')


def wire(k,seed,budget):
    base = dict(wire=True,seed=[0,4,7,9][seed%4],budget=budget,goal=1,checks=1+k%4,
                label=f'v{k}=',disk=True,observe=['generate','shrink'])
    spans = [['12151622342271564127',0,1,False],['4292566895643532246',0,1,False]]
    def result(p,calls,events,error):
        files = [len(events),True,1,True] if p['disk'] else [0,not events,0,False]
        return dict(calls=calls,events=events,failures=[error],info=['Hegel Statistics'],files=files)
    def generated(name,**changes):
        p = dict(base,**changes)
        goal = p['goal']
        events = []
        def event(x,phase):
            if phase and phase not in p['observe']:
                return
            status = 'gave_up' if x==0 else 'failed' if x>=goal else 'passed'
            counts = dict(satisfied=p['checks']+int(x>0),unsatisfied=int(x==0))
            data = dict(notes=[p['label']+str(x)],phase=phase,
                        data_status={'gave_up':1,'passed':2,'failed':3}[status],
                        reproduction_blob=canonical((x,)) if x>=goal else None,
                        choice_nodes=[alternative_node(x,3)],choice_spans=spans)
            if phase=='shrink':
                if x==0:
                    action,index,invocation = 'reduce_each_alternative',1,1
                elif x==2 and goal==1:
                    action,index,invocation = 'try_shortening_via_increment',1,75
                else:
                    action,index,invocation = 'binary_search_integer_towards_zero',2 if x==1 else 7,34
                data['shrink'] = {'pass':action,'candidate':index,'invocation':invocation,'sweep':'fast',
                                  'kind':'probe' if invocation==75 else 'full','misaligned':False,
                                  'accepted':x==goal}
            events.append([status,True,True,[counts],data])
        prefix = [0] if budget>1 else []
        for x in prefix+[3]:
            event(x,'generate')
        for x in range(3):
            event(x,'shrink')
        event(goal,None)
        calls = prefix+[3]*6+[0,1,2,goal]
        return name,p,result(p,calls,events,['ValueError',[goal]])
    yield generated('all')
    yield generated('raised',goal=2)
    yield generated('callback',disk=False)
    yield generated('generation',observe=['generate'])
    yield generated('shrinking',observe=['shrink'])
    yield generated('confirmation',observe=[])
    for name,x,goal in [('minimum',1,1),('minimum-changed',1,2),('probe-changed',2,2),
                        ('probe-fixed',2,3),('callback-replay',1,1)]:
        p = dict(base,blob=canonical((x,)),goal=goal,disk=name!='callback-replay')
        hit = x>=goal
        error = ['ValueError',[x]] if hit else ['DidNotReproduce',[]]
        yield name,p,result(p,[x]*(1 if hit else 4),[],error)


def partitions(k,seed,budget):
    inner,x,_,y = [(0,7,1,5),(3,4,4,8),(5,3,6,1),(1,5,0,7)][seed%4]
    depth = (k-2+seed)%3
    def group(message,children,notes):
        ordinary = all(c[1] for c in children)
        return ['_MultipleExceptions' if ordinary else 'MultipleFailures',ordinary,message,notes,children]
    def keep(tree,selected,match):
        if isinstance(tree[2],list):
            return tree if (tree[0]==selected)==match else None
        members = [part for c in tree[4] if (part:=keep(c,selected,match)) is not None]
        return group(tree[2],members,tree[3]) if members else None
    def step(name,mode='alarm',select='alarm',digits=(x,y),fail=(x,y),multiple=False):
        p = dict(partitions=True,seed=inner,budget=budget,special=x,depth=depth,mode=mode,
                 select=select,multiple=multiple,tapes=[canonical((d,)) for d in digits],fail=list(fail))
        calls,errors = [],[]
        def leaf(kind,d,notes):
            return [kind,kind in ('LookupError','ValueError'),[] if kind=='AssumeFailed' else [d],
                    notes,next(indices)]
        indices = iter(range(len(digits)*2))
        for d in digits:
            if d not in fail or (d==x and mode=='reject'):
                calls.extend([d]*4)
                continue
            calls.append(d)
            note = [f'x_1 = {d}']
            if d==y:
                errors.append(leaf('ValueError',d,note))
            elif mode in ('plain','alarm'):
                errors.append(leaf('LookupError' if mode=='plain' else 'Alarm',d,note))
            else:
                kind = 'AssumeFailed' if mode=='mixed' else 'Alarm'
                tree = group('inner',[leaf(kind,d,[]),leaf('ValueError',d,[])],[])
                for i in range(depth):
                    tree = group(str(i),[tree],[])
                tree[3] = note
                errors.append(tree)
        if not errors:
            message = (f'reproduce_failure: none of the {len(digits)} supplied failure blobs reproduced a failure. '
                       'The failures may have been fixed, or, for nondeterministic blobs, they may not have recurred '
                       'within the replay budget. Re-run to retry, or remove the decorators once the failures are fixed.')
            tree = ['DidNotReproduce',True,[message],[],0]
        elif len(errors)==1:
            tree = errors[0]
        else:
            tree = group(f'Property-based test failed with {len(errors)} distinct failures.',errors,[])
        result = dict(calls=calls,failures=[tree],split=None,subgroup=None,remaining=None)
        if isinstance(tree[2],str):
            selected = dict(alarm='Alarm',value='ValueError',reject='AssumeFailed')[select]
            noted = group(tree[2],tree[4],tree[3]+['outer'])
            yes,no = (keep(noted,selected,m) for m in (True,False))
            result.update(split=[yes,no],subgroup=yes,remaining=no)
        return name,p,result
    yield step('alarm')
    yield step('ordinary','plain','value')
    yield step('reverse',digits=(y,x),multiple=True)
    yield step('fix-alarm',fail=(y,))
    yield step('fix-value',fail=(x,))
    yield step('fix-both',fail=())
    yield step('nested','nested','value')
    yield step('nested-only','nested','alarm',fail=(x,))
    yield step('duplicate','nested','value',digits=(y,x,y))
    yield step('duplicate-only','nested','value',digits=(y,x,y),fail=(y,))
    yield step('missing-type','nested','reject')
    yield step('mixed','mixed','reject')
    yield step('only-control','reject','reject')
    yield step('control-miss','reject','reject',fail=(x,))


def annual(k,seed,budget):
    import datetime as dt
    delta = dt.timedelta
    idx = seed%4
    year,inner,first,base,shift = [(2024,0,7,20700,-1800),(2000,1,5,-12600,3600),
                                   (2100,3,4,1234,1800),(2023,4,8,-18000,-3600)][idx]
    x = first if budget==1 else 0
    weekday = (k+4)%7
    start = -900-(k-2)%7200
    end = 87300+(k-2)%7200
    # Count back from November rather than interpreting a week number.
    october = dt.datetime(year,11,1)-delta(days=1)
    last = october-delta(days=(october.weekday()-weekday)%7)
    julian = dt.datetime(year,3,1)+delta(seconds=start)
    zero = dt.datetime(year,1,1)+delta(days=59,seconds=start)
    autumn = last+delta(seconds=end)
    micro = delta(microseconds=1)
    def edges(at,change):
        lo,hi = sorted((at,at+delta(seconds=change)))
        return [lo-micro,lo,hi-micro,hi]
    def reading(at,wall,flip):
        before,after = (base,base+shift) if at!=autumn else (base+shift,base)
        lo,hi = sorted((at,at+delta(seconds=after-before)))
        if wall<lo:
            after = before
        elif wall>=hi:
            before = after
        kind = 'unique' if before==after else 'gap' if before<after else 'fold'
        offset = [before,after][(x+flip)%2]
        instant = (wall-delta(seconds=offset)).replace(tzinfo=dt.UTC)
        actual = before+after-offset if kind=='gap' else offset
        return [kind,before,after,instant.isoformat(),actual,actual!=base,'STD' if actual==base else 'DST']
    wall = edges(zero,shift)[1]
    common = dict(seed=inner,budget=budget,quiet=True,base=base,shift=shift,start=start,end=end,
                  weekday=weekday,annual='zero',flip=0,wall=wall.isoformat())
    row = [x,reading(zero,wall,0)]
    common['goal'] = row[-1][0]
    tape = canonical((x,))
    failure = [['ValueError',[str(x)]]]
    events = [[phase,'failed',dict(x_1=x),[alternative_node(x,9)],f'x_1 = {x}'] for phase in ('generate',None)]
    yield 'generate',common,dict(calls=[row]*6,events=events,hints=[tape],failures=failure,trailers=['saved'])
    def replay(name,call,**changes):
        q = dict(common,blob=tape)
        q.update(changes)
        hit = call[-1][0]==q['goal']
        return name,q,dict(calls=[call]*(1 if hit else 4),events=[],hints=[],trailers=[],
                           failures=failure if hit else [['DidNotReproduce',[]]])
    for label,at,change in [('start',zero,shift),('end',autumn,-shift)]:
        for point,w in zip(('before','lower','last','after'),edges(at,change),strict=True):
            for flip in (0,1):
                goal = 'gap' if change>0 else 'fold'
                yield replay(f'{label}-{point}-{flip}',[x,reading(at,w,flip)],wall=w.isoformat(),flip=flip,goal=goal)
    old = reading(julian,wall,0)
    yield replay('julian',[x,old],annual='julian')
    yield replay('changed',row,goal='unique')
    yield replay('replace',[x,old,row[1]],annual='julian',replace=True)
    error = ['InvalidArgument','hegel_zone_source_add_zone: zone Test/Annual: transitions are not strictly ascending']
    repaired = [x,old,error,old,row[1]]
    yield replay('repair',repaired,annual='julian',replace=True,invalid=True)
    yield replay('restore',repaired+[old],annual='julian',replace=True,invalid=True,restore=True)
    for bad,message in [('julian','day=0 must be an int from 1 to 365'),('zero','day=366 must be an int from 0 to 365'),
                        ('weekday','weekday=7 must be an int from 0 to 6'),
                        ('clock','time=datetime.timedelta(days=6, seconds=82801) must be a whole number of seconds, '
                         'at most 6 days, 23:00:00 from zero')]:
        yield 'invalid-'+bad,dict(common,blob=tape,bad_rule=bad),dict(calls=[[x]],events=[],hints=[],trailers=[],
                                                                     failures=[['InvalidArgument',[message]]])


def loading(k,seed,budget):
    inner,first,offset = [(0,7,20700),(1,5,-12600),(3,4,1234),(4,8,-3600)][seed%4]
    x = first if budget==1 else 0
    tape = canonical((x,))
    base = dict(loading='version',seed=inner,budget=budget,quiet=True,offset=offset,
                attempts=2+k%3,data='fields',goal='next')
    failure = [['ValueError',[str(x)]]]
    version = [x,f'release-{x}',f'release-{x}','next']
    events = [[phase,'failed',dict(x_1=x),[alternative_node(x,9)],f'x_1 = {x}'] for phase in ('generate',None)]
    yield 'generate',base,dict(calls=[version]*6,events=events,hints=[tape],failures=failure,trailers=['saved'])
    def replay(name,p,call,result):
        hit = result==p['goal']
        return name,dict(p,blob=tape),dict(calls=[call]*(1 if hit else 4),events=[],hints=[],trailers=[],
                                           failures=failure if hit else [['DidNotReproduce',[]]])
    yield replay('version',base,version,'next')
    yield replay('version-changed',dict(base,goal=version[1]),version,'next')
    def step(name,mode,goal=offset,**opts):
        p = dict(base,loading=mode,goal=goal)
        p.update(opts)
        row = [x]
        unknown = 'unknown time zone "Test/Key"; names are matched exactly as the zone source spells them (the bundled database as IANA does), plus Etc/Unknown'
        def error(message):
            return ['error','hegel_timezone_offset_at_in: '+message,mode=='raise']
        def read(year,value):
            return ['read',year,value,False,'FIX' if value else 'OLD']
        probes = [['probe',946684800],['after',946684800]] if p['data']=='oracle' else []
        if mode=='eager':
            row.extend(probes)
            row.append('ready')
            result = offset
        else:
            if p.get('alias'):
                row.append(['first','Test/Alias'])
            direct_miss = mode=='missing' and not p.get('alias') and not p.get('declare')
            cached = direct_miss or mode=='positive'
            for i in range(p['attempts']):
                if not i or not cached:
                    row.append(['first','Test/Key'])
                if mode=='positive':
                    row.append(read(2000,0))
                elif mode=='raise':
                    row.append(error("the zone source's loader for \"Test/Key\" failed: ValueError: busy"))
                elif p.get('alias'):
                    row.append(error("the zone source's name \"Test/Alias\" links to \"Test/Key\", which it does not know"))
                elif p.get('declare'):
                    row.append(error("the zone source's loader supplied no data for \"Test/Key\""))
                else:
                    row.append(error(unknown))
            row.append('ready')
            if not cached:
                row.append(['second','Test/Key'])
                row.extend(probes)
            result = None if direct_miss else 0 if cached else offset
        for year in (1950,2050):
            row.append(error(unknown) if result is None else read(year,result))
        if p.get('overwrite'):
            result = offset
            row.append(read(2050,result))
        return replay(name,p,row,result)
    yield step('missing','missing')
    yield step('missing-changed','missing',None)
    yield step('repair-miss','missing',overwrite=True)
    yield step('cached','positive',0)
    yield step('cached-changed','positive')
    yield step('replace-cached','positive',overwrite=True)
    yield step('alias','missing',alias=True)
    yield step('alias-error','raise',alias=True,attempts=1)
    yield step('direct-error','raise')
    for kind in ('fields','oracle','bytes'):
        yield step('declared-'+kind,'missing',declare=True,data=kind)
        if kind!='fields':
            yield step('eager-'+kind,'eager',data=kind)


def sequences(k,seed,budget):
    inner,first = [(0,7),(1,5),(3,4),(4,8)][seed%4]
    x = first if budget==1 else 0
    suffix = 'z'*(1+(k-2)%5)
    indent = 1+k%4
    flat = f'([{x}, {x+1}], {suffix})'
    outer = f'([{x}, {x+1}],\n {suffix}?)'
    pad = ' '*(indent+2)
    both = f'([{x},\n{pad}{x+1}!],\n {suffix}?)'
    comment = f'([{x},  # note\n{pad}{x+1}!\n ],\n {suffix}?\n)'
    base = dict(sequences='live',seed=inner,budget=budget,quiet=True,width=len(flat),
                suffix=suffix,indent=indent,keep=False,goal=flat)
    callbacks = [['write',x,True],['item',x,True],['item',x+1,True]]
    events = [[phase,'failed',{},[alternative_node(x,9)],''] for phase in ('generate',None)]
    def failures(value,hit):
        return [['ValueError',[str(value)]]] if hit else [['DidNotReproduce',[]]]
    yield 'generate',base,dict(calls=[callbacks+[x,flat]]*6,events=events,hints=[canonical((x,))],
                               failures=failures(x,True),trailers=['saved'])
    def replay(name,p,row,hit):
        return name,p,dict(calls=[row]*(1 if hit else 4),events=[],hints=[],trailers=[],
                           failures=failures(row[-1] if 'wrapped' in p else x,hit))
    for name,width,keep,text in [('fit',len(flat),False,flat),('outer',len(flat)-1,False,outer),
                                 ('prefix',8,False,outer),('inner',7,False,both),('tight',6,False,both),
                                 ('comment',len(flat),True,comment),('wide',80,True,comment)]:
        p = dict(base,blob=canonical((x,)),width=width,keep=keep,goal=text)
        yield replay(name,p,callbacks+[x,text],True)
        if name in ('inner','comment'):
            yield replay(name+'-changed',dict(p,goal=flat),callbacks+[x,text],False)
    # False, True, False. Failing to print item two leaves the middle bit for the suffix.
    for sink in ('live','noop','silent'):
        live = sink=='live'
        for wrapped in (False,True):
            missing = not wrapped and sink!='silent'
            row = [['item',0,live],['draw',False]]
            if live:
                row.append(['show',False])
            row.append(['item',1,live])
            if missing:
                row.append('NotPrintable')
            else:
                row.append(['draw',True])
                if live:
                    row.append(['show',True])
            row.extend([('[False, ]' if missing else '[False,\n True]') if live else '',missing])
            name = sink+('-wrapped' if wrapped else '-bare')
            q = dict(base,sequences=sink,blob='AAMAAAABAAEBAQA=',width=11,wrapped=wrapped,goal=True)
            yield replay(name,q,row,missing)
            yield replay(name+'-inverse',dict(q,goal=False),row,not missing)


def gates(k,seed,budget):
    # Select two distinct first occurrences using ordinary passing examples.
    # This prefix has no rejections, health checks, explicit cases or failures.
    hi = 1000000+k-2
    for inner in range(seed,seed+100):
        trace = ref.record(dict(kind='integer',lo=0,hi=hi),inner,budget=52)['trace']
        xs = [e['draws'][0] for e in trace][int(budget==1):][:51]
        if len(xs)==51 and xs.index(xs[49])==49 and xs.index(xs[50])==50:
            break
    else:
        raise ValueError(('no distinct cutoff witnesses',seed))
    early,late = xs[49:]
    tapes = {d:canonical((d,)) for d in (early,late)}
    phases = {'explicit','generate','reuse','target','shrink'}
    checks = {'filter_too_much','too_slow','test_cases_too_large','large_initial_test_case'}
    health = ['FailedHealthCheck',[
        'FailedHealthCheck: FilterTooMuch — it looks like this test is filtering out too many inputs. '
        '50 inputs were rejected by assume() or a filter while only 0 valid inputs were generated. '
        'If this is expected, suppress the FilterTooMuch health check with the suppress_health_check setting.\n'
        'The failed health check is HealthCheck.filter_too_much; suppress it with suppress_health_check=[HealthCheck.filter_too_much].'],[]]
    def step(name,omit=('shrink',),enable=('filter_too_much',),both=True,replay=None,reverse=False):
        active = phases.difference(omit)
        suppressed = checks.difference(enable)
        schedule = [[x,'both' if both else 'draw'] for x in ((early,late) if reverse else (late,early))]
        p = dict(gates=True,seed=inner,hi=hi,budget=budget,omit=list(omit),enable=list(enable),
                 explicit=-k,multi=both,schedule=schedule)
        if replay is not None:
            p['blob'] = tapes[replay]
        def run(wanted):
            notes = [f'x_1 = {wanted}']
            failure = ['ValueError',[str(wanted)],notes]
            if replay is not None:
                hit = wanted==replay
                return dict(calls=[replay]*(1 if hit else 4),cause=None,
                            failures=[failure if hit else ['DidNotReproduce',[],[]]])
            calls,errors,cause = [],[],None
            if 'explicit' in active:
                calls.append(-k)
                if both:
                    errors.append(['LookupError',[str(-k)],[f'x_1 = {-k}']])
            if 'generate' in active:
                calls.extend(xs[:50])
                if wanted==late and 'filter_too_much' not in suppressed:
                    if errors:
                        cause = health
                    else:
                        errors.append(health)
                else:
                    calls.extend([wanted]*(6 if wanted==late else 5))
                    notes.append('To reproduce this failure, add this decorator below @hegel.test:\n'
                                 f'    @hegel.reproduce_failure("{tapes[wanted]}")')
                    errors.append(failure)
            if len(errors)==2:
                errors = [['_MultipleExceptions',errors]]
            return dict(calls=calls,cause=cause,failures=errors)
        result = run(schedule[0][0])
        result.update(retry=run(schedule[1][0]),settings=[sorted(active),sorted(suppressed)])
        return name,p,result
    yield step('cutoff',both=False)
    yield step('reverse',both=False,reverse=True)
    yield step('released',both=False,enable=())
    yield step('other-check',both=False,enable=('too_slow',))
    yield step('cause')
    yield step('group',enable=())
    yield step('generated-only',omit=('explicit','shrink'))
    yield step('explicit-only',omit=('generate',))
    yield step('no-input',omit=('generate','explicit'))
    yield step('all-replay',omit=(),enable=(),replay=late)
    yield step('no-generation',omit=('generate',),replay=late)
    yield step('empty-replay',omit=sorted(phases),replay=early)


def ceilings(k,seed,budget):
    import base64
    import struct

    tiny = 2.0**-149
    normal = 2.0**-126
    bit = bool(k % 2 == 0)
    # All mantissa bits set. The scaled range cancels the clipped minimum.
    raw = ((1023 + 128 + (k-2)%896) << 52) | (1 << 63) | ((1 << 52)-1)

    def word(x):
        return struct.unpack('<Q', struct.pack('<d', x))[0]

    def step(name, upper, result, *, source=raw, sub=False, opened=True, negative=True):
        key = 'max_value_exclusive' if opened else 'max_value'
        blob = base64.b64encode(struct.pack('<BIBQBB',0,2,2,source,1,bit)).decode()
        p = dict(ceilings={key:upper}, subnormal=sub, blob=blob, seed=seed,
                 budget=budget, negative=negative)
        match = result is not None and (result < 0) == negative
        draw = [] if result is None else [struct.pack('>d', result).hex(), bit]
        return name,p,dict(calls=[draw]*(1 if match else 4),
                           failures=[['Matched' if match else 'DidNotReproduce']])

    yield step('open-zero',0.,-tiny)
    yield step('open-minus-zero',-0.,-tiny)
    yield step('opposite',0.,-tiny,negative=False)
    yield step('adjacent',0.,-(2.0**76),source=raw-1)
    yield step('projected',0.,None,source=word(-tiny))
    yield step('enabled',0.,-tiny,source=word(-tiny),sub=True)
    yield step('normal',0.,-normal,source=word(-normal))
    yield step('inside',-k*tiny,-(k+1)*tiny)
    yield step('excluded',-k*tiny,None,source=word(-(k+1)*tiny))
    yield step('restored',-k*tiny,-(k+1)*tiny,source=word(-(k+1)*tiny),sub=True)
    yield step('last-subnormal',-normal+tiny,-normal+tiny,opened=False,sub=None)
    yield step('cross',-normal+tiny,-normal,sub=None)
    yield step('closed',-normal,-normal,opened=False,sub=None)
    yield step('past',-normal,-normal-tiny,sub=None)
    yield step('stale',-normal+tiny,None,source=word(-normal+tiny),sub=None)
    yield step('retry',-normal+tiny,-normal,source=word(-normal),sub=None)


def floors(k,seed,budget):
    import base64
    import math
    import struct

    bit = k%2 == 0
    normal, tiny = 2.0**-126, 2.0**-149
    largest = float.fromhex('0x1.fffffep127')
    neighbor = math.nextafter(largest,math.inf)
    huge = 2.0**(128+(k-2)%896)

    def step(name, floor, result, *, raw=huge, width=32, infinity=True, sub=False,
             opened=True, below=False, threshold=normal, invalid=False):
        key = 'min_value_exclusive' if opened else 'min_value'
        blob = base64.b64encode(struct.pack('<BIBdBB',0,2,2,raw,1,bit)).decode()
        p = dict(floors={key:floor,'allow_infinity':infinity}, subnormal=sub,
                 width=width, blob=blob, seed=seed, budget=budget, negative=below,
                 threshold=threshold)
        if invalid:
            message = f'{key}={floor!r} leaves only inf, but allow_infinity=False excludes it'
            return name,p,dict(calls=[],failures=[['InvalidArgument',message]])
        match = result is not None and (result < threshold) == below
        draw = [] if result is None else [struct.pack('>d',result).hex(),bit]
        return name,p,dict(calls=[draw]*(1 if match else 4),
                           failures=[['Matched' if match else 'DidNotReproduce']])

    yield step('disabled',0.,normal)
    yield step('finite-only',0.,None,infinity=False)
    yield step('retry',0.,normal)
    yield step('opposite',0.,normal,below=True)
    yield step('enabled',0.,tiny,sub=True,below=True)
    yield step('direct',0.,normal,raw=normal,infinity=False)
    yield step('inside',k*tiny,normal)
    yield step('across',-normal,normal)
    yield step('signed',-normal,-normal+tiny,sub=None,below=True)
    yield step('minus-zero',-tiny,-0.,below=True)
    yield step('infinite',0.,math.inf,raw=math.inf)
    yield step('no-infinity',0.,None,raw=math.inf,infinity=False)
    yield step('closed',largest,largest,opened=False)
    yield step('neighbor',largest,largest,raw=neighbor,opened=False)
    yield step('clipped',largest,None,raw=neighbor,opened=False,infinity=False)
    yield step('excluded',largest,None,raw=neighbor)
    yield step('only-infinity',largest,math.inf,raw=math.inf)
    yield step('empty',largest,None,infinity=False,invalid=True)
    yield step('widen',largest,neighbor,raw=neighbor,width=64,infinity=False)
    yield step('wide-power',largest,huge,width=64,infinity=False)
    yield step('wide-infinity',largest,None,raw=math.inf,width=64,infinity=False)


def specials(k,seed,budget):
    import base64
    import struct

    bit = budget%2 == 1
    sign = (k%2) << 63
    infinity = sign | 0x7ff0000000000000
    nan = infinity | (k-1)
    edge = sign | 0x47efffffe0000000
    power = sign | ((1151+(k-2)%896)<<52)

    def step(name,raw,result,*,width=32,allow_nan=True,allow_inf=False,opposite=False):
        blob = base64.b64encode(struct.pack('<BIBQBB',0,2,2,raw,1,bit)).decode()
        negative = result is not None and bool(result>>63) and raw!=nan
        p = dict(specials=dict(allow_nan=allow_nan,allow_infinity=allow_inf),
                 width=width,subnormal=None,blob=blob,seed=seed,budget=budget,
                 negative=negative ^ opposite)
        draw = [] if result is None else [f'{result:016x}',bit]
        match = result is not None and not opposite
        return name,p,dict(calls=[draw]*(1 if match else 4),
                           failures=[['Matched' if match else 'DidNotReproduce']])

    yield step('payload',nan,nan)
    yield step('opposite',nan,nan,opposite=True)
    yield step('neither',nan,None,allow_nan=False)
    yield step('both',nan,nan,allow_inf=True)
    yield step('infinity',infinity,infinity,allow_inf=True,allow_nan=False)
    yield step('blocked',infinity,None)
    yield step('edge',edge,edge)
    yield step('rounded',edge+1,edge,allow_inf=True)
    yield step('outside',edge+1,None)
    yield step('overflow',power,0xc7efffffe0000000,allow_inf=True)
    yield step('clipped',power,None)
    yield step('wide',power,power,width=64)
    yield step('finite',power,power,width=64,allow_nan=False)
    yield step('wide-payload',nan,nan,width=64)
    yield step('wide-neither',nan,None,width=64,allow_nan=False)
    yield step('wide-blocked',infinity,None,width=64)


seeds = {
    1581103:(specials,),
    1580101:(floors,),
    1579101:(ceilings,),
    1577101:(gates,),
    1576101:(sequences,),
    1575101:(loading,),
    1574101:(annual,),
    1573101:(partitions,),
    1572101:(wire,),
    1571101:(profiles,),
    1570101:(layout,),
    1569101:(command,),
    1568101:(workers,),
    1567101:(sources,),
    1566101:(civil,),
    1565101:(internet,),
    1564101:(addresses,),
    1563101:(alternatives,),
    1562101:(rendering,),
    1561101:(calendar,),
    1560101:(ticks,),
    1559101:(patterns,),
    1604101:(ties,),
    1603101:(ordinals,),
    1602101:(journal,),
    1601101:(handoff,),
    1600101:(publication,),
    1599101:(restoration,),
    1598101:(masking,),
    1597101:(reservations,),
    1558101:(dispatch,),
    1557101:(wrappers,),
    1556101:(representatives,),
    1555101:(fields,),
    1554101:(picks,),
    1553101:(registry,),
    1530101:(database,origins), 1531101:(pool,search), 1532101:(edits,),
    1533101:(visibility,persistence,rounding), 1534101:(health,repeat,accounting),
    1535101:(projections,iterator), 1536101:(omitted,scores), 1538211:(frontier,),
    1541101:(identity,confirmation,signals), 1542101:(walks,),
    1543101:(rules,attempts), 1544101:(listeners,reentrant), 1545101:(competition,), 1546101:(cadence,), 1547101:(octets,), 1548101:(suffix,), 1549101:(minima,), 1550101:(spines,), 1551101:(grammar,), 1552101:(clocks,),
}
laws = {law.__name__:(law,seed) for seed,batch in seeds.items() for law in batch}


if __name__=='__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('law',choices=laws)
    parser.add_argument('--seed',type=int)
    parser.add_argument('--subset')
    args = parser.parse_args()
    law,default = laws[args.law]
    print(json.dumps(run(law,default if args.seed is None else args.seed,args.subset),indent=2))
