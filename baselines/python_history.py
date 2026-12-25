"""Exercise the same public calls under isolated upstream and native imports."""
import json
from pathlib import Path
import sys
import os
import unicodedata
from tempfile import TemporaryDirectory

os.environ["HEGEL_EXPERIMENTAL_OBSERVABILITY_CHOICES"] = "1"

if sys.flags.no_site:
    local = Path(__file__).resolve().parents[1] / "implementations/python"
    sys.path.insert(0, str(local))
elif not sys.flags.isolated:
    raise RuntimeError("use -I for the original or -S for the native package")

import hegel as h
from hegel import generators as g
from hegel.explicit import ExplicitCase

if sys.flags.no_site:
    if Path(h.__file__).resolve().parent != local / "hegel":
        raise RuntimeError("wrong native package")
elif (h.__version__, h._native.version()) != ("0.6.1", "0.53.8"):
    raise RuntimeError("wrong original package")


def restoration(tc,p,row):
    pool = h.Pool(tc)
    objects = [[] for _ in range(p['count']+1)]
    def identity(item):
        return next(i for i,obj in enumerate(objects) if item is obj)
    for obj in objects[:-1]:
        pool.add(obj)
    def inspect(item):
        row['seen'].append([identity(item),len(pool)])
        if len(row['seen'])==1:
            pool.add(objects[-1])
            row['peek'] = identity(tc.draw(pool.values_reusable()))
        if len(row['seen'])<p['decision']:
            return False
        if p['restoration']=='raise':
            raise LookupError('predicate')
        if p['restoration']=='reject':
            tc.reject()
        return True
    try:
        item = tc.draw(pool.values_consumed().filter(inspect))
        row['taken'] = identity(item)
    except LookupError:
        row['taken'] = None
    row['size'] = len(pool)
    row['drain'] = []
    while len(pool):
        row['drain'].append(identity(tc.draw(pool.values_consumed())))
    row['tail'] = tc.draw(g.integers(0,p['hi']))
    if not p.get('repair'):
        raise ValueError(row['tail'])


def machine(tc,p):
    pool = h.Pool(tc)
    for item in p['items']:
        pool.add(item)
    machine = h.Machine(tc).steps(1)
    candidates, taken, sizes, drain = [], [], [], []
    attempts = 0

    def predicate(item):
        candidates.append(item)
        if len(candidates)<p['decision']:
            return False
        if p['mode']=='inside':
            tc.reject()
        return p['mode']!='exhaust'

    @machine.rule('take')
    def take(tc):
        nonlocal attempts
        attempts += 1
        if attempts==1:
            source = pool.values_reusable() if p['mode']=='reuse' else pool.values_consumed()
            taken.append(tc.draw(source.filter(predicate)))
            tc.reject()
        while len(pool):
            drain.append(tc.draw(pool.values_consumed()))

    machine.invariant('size',lambda tc:sizes.append(len(pool)),always_run=True)
    machine.run()
    return dict(candidates=candidates,taken=taken,sizes=sizes,drain=drain,attempts=attempts)


def choice(tc,p,calls):
    entry = []
    calls.append(entry)
    if 'items' in p:
        value = tc.draw(g.sampled_from(p['items']),name='item')
        entry.append(value)
        fail = value==p['trigger']
    elif 'width' in p:
        gen = g.recursive(g.just(p['leaf']),lambda c:g.tuples(*([c]*p['width'])),
                          max_depth=1,max_leaves=1)
        entry.append(tc.draw(gen,name='tree'))
        entry.append(tc.draw(g.booleans(),name='bit'))
        fail = entry[1]==p['trigger']
    else:
        opts = p['options']
        text = tc.draw(g.text(max_size=p['maximum'],**opts),name='text')
        if p.get('normalize'):
            text = unicodedata.normalize('NFC',text)
        entry.append(text)
        fail = unicodedata.normalize('NFC',text)!=text if p['trigger'] else text==p['composed']
    if fail:
        raise ValueError(*entry)


def repetitions(tc,p,calls):
    attempted,admitted = [],[]
    calls.append([attempted,admitted])
    balance = 0
    def step():
        nonlocal balance
        x = tc.draw(g.integers(0,3))
        attempted.append(x)
        if x==0 and not p.get('late'):
            balance = p['charge']
        tc.assume(x!=0 or p.get('admit',False))
        admitted.append(x)
        if x==0 and p.get('late'):
            balance = p['charge']
        if balance+x>=p['limit']:
            raise ValueError(balance+x)
    tc.repeat(step)
    raise AssertionError('repeat returned')


def nest(tc,label):
    tc.start_span(label)
    nest(tc,label)


def depth(tc,p,calls):
    bit = tc.draw(g.booleans())
    calls.append(bit)
    if bit:
        tc.reject()
    if not p['depth']:
        nest(tc,p['label'])
    for _ in range(p['depth']):
        tc.start_span(p['label'])
    for _ in range(p['depth']):
        tc.stop_span()


def account(tc,p,x):
    if p.get('early'):
        tc.assume(x!=1)
    tc.event('visit')
    tc.event('visit')
    tc.event('branch'+str(x))
    readings = [x,x+p['scale']]
    for value in reversed(readings) if p.get('reverse') else readings:
        tc.event_value('reading',value)
    if p.get('collision'):
        tc.event('reading')
    tc.assume(x!=1)
    tc.event('accepted')


def project(tc,p,calls):
    trace = []
    calls.append(trace)
    lo = p['base']
    def mark(name,x):
        trace.append([name,x])
        return x
    seen = set()
    def a(x):
        high = (mark('a',x)-lo)//2
        if p.get('premature'):
            if high in seen:
                return 0
            seen.add(high)
        return high
    def b(x):
        return (mark('b',x)-lo)%2
    def joint(x):
        return divmod(mark('joint',x)-lo,2)
    for kind in p['chain']:
        if kind=='dict':
            g0 = g.integers(lo,lo+2)
            keys = g0.map(lambda x:(mark('key',x)-lo)%2)
            values = g0.map(lambda x:mark('value',x))
            result = tc.draw(g.dicts(keys,values,min_size=2,max_size=2))
            trace.append(['dict',[[k,v] for k,v in result.items()]])
        else:
            projectors = {'ab':(a,b),'ba':(b,a),'a':a,'b':b,'joint':joint}
            xs = tc.draw(g.lists(g.integers(lo,lo+3),min_size=2,max_size=2,
                                 unique_by=projectors[kind]))
            trace.append(['list',xs])
    x = mark('suffix',tc.draw(g.integers(lo,lo+3)))
    if x==p['fail_at']:
        raise ValueError(x)


def consume(tc,p,calls):
    entry = []
    calls.append(entry)
    item = g.lists(g.integers(0,5),min_size=1,max_size=1)
    factory = g.iterables if p['stream'] else g.lists
    source = tc.draw(factory(item,min_size=2,max_size=2),name='stream')
    entry.append(repr(source))
    first = next(iter(source))
    if p.get('mutate',True):
        first.append(p['marker'])
    entry.extend([repr(source),first,list(source),list(source)])
    suffix = tc.draw(g.integers(0,7),name='suffix')
    entry.append(suffix)
    if len(entry[3])==p['remaining'] and suffix>=p['minimum']:
        raise ValueError(suffix)


def boundary(tc,p,calls):
    sign = p['sign']
    anchor = p['anchor']
    entry = []
    calls.append(entry)
    def child(x):
        entry.append(['parent',x])
        bound = anchor+x+p['delta']
        if p.get('converted'):
            bound = float(bound)
        far = p.get('far')
        gen = g.integers(bound,far) if sign>0 else g.integers(far,-bound)
        def admit(value):
            entry.append(['test',value])
            return value>=p['cutoff']
        return gen.map(lambda n:sign*n-anchor).filter(admit)
    y = tc.draw(g.integers(-1,1).flat_map(child))
    entry.append(['child',y])
    edge = anchor+2**127
    z = tc.draw(g.integers(-edge,edge))
    entry.append(['suffix',z])
    if z==p['fail_at']:
        raise ValueError(z)


def schedule(tc,p,calls):
    machine = h.Machine(tc).steps(p['steps'])
    row = dict(path='',accepted=0,checks=[],probes=[])
    calls.append(row)
    def rule(letter):
        def apply(tc):
            row['path'] += letter
            tc.assume(len(row['path'])>=p['accept'])
            row['accepted'] += 1
        return apply
    for letter,weight in zip('AB',p['weights']):
        machine.rule(letter,rule(letter),weight=weight)
    machine.invariant('audit',lambda tc:row['checks'].append(len(row['path'])),always_run=True)
    if 'always' in p:
        def probe(tc):
            n = len(row['path'])
            row['probes'].append(n)
            if n and row['probes'].count(n)==p['visit']:
                raise ValueError(n)
        machine.invariant('probe',probe,always_run=p['always'])
    machine.run()
    row['end'] = True
    if 'always' not in p:
        row['suffix'] = tc.draw(g.integers(p['base'],p['base']+9))
        if not p.get('repair'):
            raise ValueError(row['suffix'])


def walk(tc,p,calls):
    row = []
    calls.append(row)
    streams = [tc]
    def visit(program):
        for op in program:
            if 'clone' in op:
                streams.append(tc.clone())
                row.append("clone")
            elif 'span' in op:
                tc.start_span(op['span'])
                visit(op['body'])
                tc.stop_span(op.get('discard',False))
            elif 'probability' in op:
                row.append(tc.draw(g.weighted_booleans(op['probability'])))
            else:
                stream = streams[op.get('stream',0)]
                row.append(stream.draw(g.integers(op['low'],op['high'])))
    i = len(calls)-1
    visit(p['paths'][i%len(p['paths'])])
    row.append('end')
    if p.get('change') and i==0:
        raise KeyError('first')
    if 'cutoffs' in p and row[0]<p['cutoffs'][i%len(p['paths'])]:
        return
    if i+1>=p.get('until',1):
        raise ValueError('hit')


def structure(tc,p,calls):
    x = tc.draw(g.integers(p['lo'],p['hi']),name='x')
    calls.append(x)
    if p.get('extra') and len(calls)<p['until']:
        tc.draw(g.booleans())
        calls.append('unexpected suffix')
    if len(calls)<p.get('until',1) or p.get('repair') or x==p.get('allow_value'):
        return
    if p['structure']=='publication':
        visit = len(calls)
        tc.event('visit-'+str(visit))
        if visit >= p['change']:
            mode = p['mode']
            if mode == 'pass':
                return
            if mode == 'reject':
                tc.reject()
            if mode == 'extra':
                tc.draw(g.booleans())
                calls.append('unexpected suffix')
            if mode == 'replace':
                raise TypeError(x)
        raise ValueError(x)
    if p['structure']=='signals':
        leaves = [h.AssumeFailed(),h.InvalidArgument('bad')]
        if x and not p.get('remove'):
            leaf = ValueError(x)
            if p.get('wrap') and x==1:
                leaf = ExceptionGroup('wrap',[leaf])
            leaves.append(leaf)
        if p.get('reverse'):
            leaves.reverse()
        group = BaseExceptionGroup('inner',leaves)
        for _ in range(p['layers']):
            group = BaseExceptionGroup('layer',[group])
        raise BaseExceptionGroup('outer',[h.StopTest(),group])
    if 'switch' in p:
        i = len(calls)
        changed = i>=p['switch']
        kind = IndexError if changed and p['structure']=='type' else KeyError
        try:
            if changed and p['structure']=='site':
                raise KeyError(0)
            raise kind(0 if p['structure']=='site' else i)
        except LookupError:
            raise ValueError('outer') from None
    if p['structure'] in ('hidden','direct','mask'):
        try:
            if x==p['lo']:
                raise KeyError('same')
            raise KeyError('same')
        except KeyError as original:
            cause = dict(hidden=None,direct=original,mask=KeyError(x))[p['structure']]
            raise ValueError('outer') from cause
    a,b = ValueError(x),TypeError(x)
    leaves = [a,b]
    mode = p['structure']
    if x==p['hi']:
        if mode=='reverse':
            leaves.reverse()
        if mode=='wrap':
            leaves = [ExceptionGroup('inner',leaves)]
        if mode=='repeat':
            leaves.append(a)
    for _ in range(p['layers']):
        leaves = [ExceptionGroup(str(x),leaves)]
    raise ExceptionGroup(str(x),leaves)


def tree(exc):
    if isinstance(exc,BaseExceptionGroup):
        kind = 'MultipleFailures' if isinstance(exc,h.MultipleFailures) else type(exc).__name__
        return [kind,[tree(e) for e in exc.exceptions]]
    if isinstance(exc,(h.Flaky,h.DidNotReproduce)):
        return [type(exc).__name__,[]]
    if isinstance(exc,ValueError) and exc.__context__ is not None:
        return ['ValueError',str(exc),tree(exc.__context__),tree(exc.__cause__) if exc.__cause__ else None]
    return [type(exc).__name__,[str(x) for x in exc.args]]


def handoff(p):
    import threading
    from concurrent.futures import ThreadPoolExecutor
    from hegel.observability import (add_observability_callback as add,
                                     remove_observability_callback as remove)
    calls, events, hints, failures = [], [], [], []
    mode = p['handoff']
    owner = None

    def record(name,o,ids):
        scope = 'global' if ids==(owner,) else 'wrong' if ids else 'local'
        if threading.get_ident()!=owner:
            scope = 'parent'
        if isinstance(o,h.TestCaseObservation):
            data = [o.metadata.phase,o.status,o.metadata.choice_nodes,o.features]
        else:
            lines = [line.strip() for line in o.content.splitlines()
                     if line.strip() and 'Typical runtimes' not in line and ' seconds)' not in line]
            data = [o.title,lines]
        events.append([name,scope,len(calls),data])

    def new(o,*ids):
        record('new',o,ids)

    def swap():
        remove(old)
        add(new,all_threads=True)

    def old(o,*ids):
        record('old',o,ids)
        if mode in ('delivery','raise') and isinstance(o,h.TestCaseObservation):
            swap()
            if mode=='raise':
                raise RuntimeError('final observer')

    def prop(tc):
        x = tc.draw(g.integers(0,p['hi']))
        calls.append(x)
        i = len(calls)
        if i==p['at'] and mode not in ('delivery','raise'):
            swap()
        tc.event('visit')
        tc.event_value('ordinal',i)
        tc.target(i,'score')
        if i==6 and p['abort']:
            tc.reject()
        if 'blob' not in p:
            raise ValueError(x)

    def run():
        nonlocal owner
        owner = threading.get_ident()
        if mode in ('local','delivery','raise'):
            add(old)
        try:
            h.run(prop,database=None,seed=p['seed'],test_cases=p['budget'],
                  phases=[h.Phase.generate],observability_phases=[],
                  nondeterminism_strictness='error',verbosity=h.Verbosity.quiet,
                  reproduce_blob=p.get('blob'),reproducer=lambda b:hints.append(b) or 'saved '+b)
        except Exception as e:
            failures.append(tree(e))
        finally:
            remove(old)
            remove(new)

    hook = sys.unraisablehook
    def unraisable(e):
        events.append(['error','local',len(calls),[e.exc_type.__name__,str(e.exc_value)]])
    try:
        sys.unraisablehook = unraisable
        if mode in ('global','parent'):
            add(old,all_threads=mode=='global')
        with ThreadPoolExecutor(max_workers=1) as pool:
            pool.submit(run).result()
    finally:
        remove(old)
        sys.unraisablehook = hook
    return dict(calls=calls,events=events,hints=hints,failures=failures)


def listeners(p):
    import threading
    from concurrent.futures import ThreadPoolExecutor
    from hegel.observability import (add_observability_callback as add,
                                     remove_observability_callback as remove,
                                     observability_enabled)
    calls, events, failures, hints = [], [], [], []
    mode, x = p['listeners'], p['x']
    stage = None
    changed = False

    def deliver(name, o, ids):
        scope = 'global' if ids == (threading.get_ident(),) else 'wrong' if ids else 'local'
        item = ([o.metadata.phase,o.status,o.metadata.choice_nodes]
                if isinstance(o,h.TestCaseObservation) else [o.title])
        events.append([stage,name,scope,item])

    def replacement(o):
        deliver('new',o,())

    def guard(o):
        deliver('guard',o,())

    def swap():
        nonlocal changed
        if not changed:
            changed = True
            remove(primary)
            add(replacement)

    def primary(o,*ids):
        deliver('old',o,ids)
        if mode in ('delivery','raise') and not changed:
            swap()
            if mode=='raise':
                raise RuntimeError('listener')

    def prop(tc):
        value = tc.draw(g.integers(x,x))
        calls.append([stage,value])
        if mode=='body':
            swap()
        if value>=p['threshold'] and stage=='first':
            raise ValueError(value)

    def emit(label):
        nonlocal stage
        stage = label
        events.append([stage,'enabled','',observability_enabled()])
        try:
            h.run(prop,seed=p['seed'],test_cases=p['budget'],database='',
                  phases=[h.Phase.generate],stop_on_first_failure=True,
                  verbosity=h.Verbosity.quiet,reproducer=lambda b:hints.append(b) or 'saved '+b)
        except Exception as e:
            failures.append([type(e).__name__,[str(a) for a in e.args]])

    def child():
        with h.observe(primary):
            emit('child')
        emit('after-child')

    class Exit(Exception):
        pass

    hook = sys.unraisablehook
    def unraisable(e):
        events.append([stage,'unraisable','',[e.exc_type.__name__,str(e.exc_value)]])
    sys.unraisablehook = unraisable
    try:
        if mode in ('parent','child'):
            for _ in range(p['copies']):
                add(primary)
            try:
                with h.observe(primary,all_threads=True):
                    emit('first')
                    with ThreadPoolExecutor(max_workers=1) as pool:
                        if mode=='child':
                            pool.submit(child).result()
                        else:
                            pool.submit(emit,'child').result()
                    emit('joined')
                    raise Exit()
            except Exit:
                emit('outside')
            for i in range(p['copies']):
                remove(primary)
                emit('remove-'+str(i))
        else:
            with h.observe(guard), h.observe(primary):
                emit('first')
                emit('second')
            remove(replacement)
            emit('outside')
        if hints:
            stage = 'repair'
            try:
                with h.observe(guard):
                    h.run(prop,seed=p['seed'],test_cases=1,database='',reproduce_blob=hints[0],
                          phases=[h.Phase.generate],verbosity=h.Verbosity.quiet)
            except h.DidNotReproduce:
                failures.append(['DidNotReproduce',[]])
    finally:
        sys.unraisablehook = hook
        for _ in range(p.get('copies',1)+1):
            remove(primary)
        remove(replacement)
    # Relative order between distinct sinks is unspecified. Preserve the
    # complete sequence within each sink, including duplicate deliveries.
    events.sort(key=lambda e:e[1:3])
    return dict(calls=calls,events=events,hints=hints,failures=failures)


def reentrant(p):
    calls, events, failures, hints = [], [], [], []
    entered = False

    def record(name,o):
        if isinstance(o,h.TestCaseObservation):
            kind = o.metadata.phase or 'final'
            events.append([name,kind,o.status,o.metadata.choice_nodes])
        else:
            kind = 'summary'
            events.append([name,kind,o.title])
        return kind

    def nested(o):
        record('nested',o)

    def observe(o):
        nonlocal entered
        if record('outer',o)==p['trigger'] and not entered:
            entered = True
            with h.observe(nested):
                try:
                    emit('inner')
                finally:
                    repair('inner')

    def emit(name,blob=None):
        def prop(tc):
            xs = []
            calls.append([name,blob is not None,xs])
            for v in p[name]:
                xs.append(tc.draw(g.integers(v,v)))
            if blob is None and (name=='outer' or xs[-1]>=p['threshold']):
                raise ValueError(name)
        def save(b):
            hints.append([name,b])
            return 'saved '+b
        h.run(prop,seed=p['seed'],test_cases=p['budget'],database='',
              phases=[h.Phase.generate],stop_on_first_failure=True,
              verbosity=h.Verbosity.quiet,reproducer=save,reproduce_blob=blob)

    def repair(name):
        for owner,blob in list(hints):
            if owner==name:
                try:
                    emit(name,blob)
                except h.DidNotReproduce:
                    failures.append([name,'DidNotReproduce'])

    hook = sys.unraisablehook
    sys.unraisablehook = lambda e:events.append(['hook',e.exc_type.__name__,str(e.exc_value)])
    try:
        with h.observe(observe):
            try:
                emit('outer')
            except Exception as e:
                failures.append([type(e).__name__,str(e)])
            repair('outer')
    finally:
        sys.unraisablehook = hook
    return dict(calls=calls,events=events,hints=hints,failures=failures)


def suffix(tc,p,calls,completed):
    completed.append(False)
    row = []
    calls.append(row)
    def draw(generator):
        value = tc.draw(generator,name='v')
        row.append(value)
        return value
    x = draw(g.integers(0,p['hi']))
    mode = p['suffix']
    if x>p['m']:
        if mode in ('grow','replace'):
            draw(g.integers(0,p['width']))
        elif mode=='bit':
            draw(g.booleans())
    elif mode in ('drop','replace','bit'):
        draw(g.integers(p['width']+1,p['width']+1))
    for i in range(p['tail']):
        draw(g.integers(i+1,i+1))
    if 'blob' not in p:
        tc.target(min(x,p['m']) if p.get('tie') else x,'s')
    tc.assume(x!=p.get('ban'))
    completed[-1] = True
    if row==p.get('fail_row'):
        raise ValueError(x)


def spine(tc,p,calls,branches):
    row = []
    calls.append(row)
    def branch(child):
        branches[-1] += 1
        return g.tuples(child,child)
    branches.append(0)
    tree = tc.draw(g.recursive(g.integers(0,p['hi']),branch,
                               max_leaves=p['leaves'],max_depth=p['levels']),name='tree')
    row.append(tree)
    after = g.integers(0,p['hi'])
    if p.get('filtered'):
        after = after.filter(lambda v:v>=p['threshold'])
    x = tc.draw(after,name='after')
    row.append(x)
    if isinstance(tree,tuple) and isinstance(tree[p['side']],tuple) and x>=p['threshold']:
        raise ValueError(x)


def grammar(tc,p,calls):
    row = []
    calls.append(row)
    def terminal(name,options):
        if 'constant' in options:
            return g.just(options['constant'])
        def render(i):
            row.append([name,i])
            return options['values'][i]
        return g.integers(0,len(options['values'])-1).map(render)
    if p.get('raw'):
        # Unscored transport control. Read the stored template as plain text.
        for _ in range(p['raw']):
            row.append(tc.draw(g.text(max_size=512)))
            row.append(tc.draw(g.integers(0,p['alphabet_end'])))
    else:
        explicit = {name:terminal(name,options) for name,options in p['terminals'].items()}
        gen = g.from_lark(p['grammar'],explicit=explicit,max_size=p['cap'])
        row.append(tc.draw(gen,name='text'))
    x = tc.draw(g.integers(0,p['alphabet_end']),name='after')
    row.append(x)
    if p['goal'] is None or x==p['goal']:
        raise ValueError(x)


def clock(tc,p,calls):
    import datetime as dt

    class Jump(dt.tzinfo):
        # One UTC transition, independent of the host's zone database.
        def fromutc(self,value):
            utc = value.replace(tzinfo=None)
            if utc<transition:
                return value
            return (value+delta).replace(fold=int(utc<transition-delta))

        def utcoffset(self,value):
            wall = value.replace(tzinfo=None)
            edge = (min if value.fold else max)(transition,transition+delta)
            return delta if wall>=edge else dt.timedelta(0)

        def dst(self,value):
            return dt.timedelta(0)

        def __repr__(self):
            return 'Jump()'

    row = []
    calls.append(row)
    base = dt.datetime.fromisoformat(p['clock'])
    delta = dt.timedelta(seconds=p['offset'])
    if 'window' in p:
        low,high = [base+dt.timedelta(seconds=t) for t in p['window']]
        zone = dt.timezone(delta)
    else:
        low = high = base
        transition = base-delta/2
        zone = Jump()
    gen = g.temporal.datetimes(low,high,zones=g.just(zone),ambiguous=p.get('fold','both'),
                               precision=p['unit'],allow_imaginary=p.get('allow',True))
    value = tc.draw(gen,name='wall')
    instant = value.astimezone(dt.UTC)
    row.append([value.isoformat(),value.fold,instant.isoformat(),
                instant.astimezone(zone).replace(tzinfo=None).isoformat()])
    bit = tc.draw(g.booleans(),name='bit')
    row.append(bit)
    if bit==p['goal'] and ('moment' not in p or p['moment']==instant.isoformat()):
        raise ValueError(bit)


def run(p, db):
    if 'gates' in p:
        return gates(p)
    if 'partitions' in p:
        return partitions(p)
    if 'journal' in p:
        return journal(p,db)
    if 'wire' in p:
        return wire(p,db)
    if 'profiles' in p:
        from contextlib import chdir
        with chdir(db):
            return profiles(p)
    if 'command' in p:
        return command(p,db)
    if 'sequences' in p or 'loading' in p or 'annual' in p or 'layout' in p or 'workers' in p or 'sources' in p or 'civil' in p or 'internet' in p or 'addresses' in p or 'rendering' in p or 'alternatives' in p:
        return rendering(p)
    if 'dispatch' in p:
        return dispatch(p)
    if 'wrappers' in p:
        return wrappers(p)
    if 'outer' in p:
        return reentrant(p)
    if 'handoff' in p:
        return handoff(p)
    if 'listeners' in p:
        return listeners(p)
    calls, events, hints, failures = [], [], [], []

    completed, branches = [], []
    def prop(tc):
        if 'restoration' in p:
            row = dict(seen=[])
            calls.append(row)
            return restoration(tc,p,row)
        if 'masking' in p:
            x = tc.draw(g.integers(p['lo'],p['hi']),name='x')
            calls.append(x)
            child = tc.clone()
            mode,label = p['masking'],p['label']
            key = 'target:'+label if label else 'target'
            def events():
                tc.event_value(key,-3)
                child.event_value(key,-7)
                if mode=='text':
                    tc.event(key)
            if mode=='before':
                events()
            child.target(x if x else 1e10,label)
            if mode in ('after','text','pass') or (mode=='reset' and not x):
                events()
            try:
                tc.target(-1,label)
            except h.InvalidArgument:
                tc.event('duplicate')
            else:
                raise AssertionError('lost target reservation')
            if mode!='pass':
                tc.assume(x!=0)
                if not p.get('miss'):
                    raise ValueError(x)
            return
        if 'reservations' in p:
            trace = []
            calls.append(trace)
            branch = tc
            for _ in range(p['levels']):
                branch = branch.clone()
            handles = (branch,tc) if p['reverse'] else (tc,branch)
            for index,score,label in p['reservations']:
                try:
                    handles[index].target(float(score),label)
                except h.InvalidArgument as error:
                    trace.append(str(error))
                else:
                    trace.append(None)
            flag = tc.draw(g.booleans())
            trace.append(flag)
            if flag == p['fail_flag']:
                raise ValueError(flag)
            return
        if 'calendar' in p:
            return calendar(tc,p,calls)
        if 'ticks' in p:
            return ticks(tc,p,calls)
        if 'patterns' in p:
            return patterns(tc,p,calls)
        if 'representatives' in p:
            return representatives(tc,p,calls)
        if 'fields' in p:
            return fields(tc,p,calls)
        if 'picks' in p:
            return picks(tc,p,calls)
        if 'registry' in p:
            return registry(tc,p,calls)
        if 'clock' in p:
            return clock(tc,p,calls)
        if 'grammar' in p:
            return grammar(tc,p,calls)
        if 'side' in p:
            return spine(tc,p,calls,branches)
        if 'suffix' in p:
            return suffix(tc,p,calls,completed)
        if 'steps' in p:
            return schedule(tc,p,calls)
        if 'paths' in p:
            return walk(tc,p,calls)
        if 'structure' in p:
            return structure(tc,p,calls)
        if 'cutoff' in p:
            return boundary(tc,p,calls)
        if 'stream' in p:
            return consume(tc,p,calls)
        if 'chain' in p:
            return project(tc,p,calls)
        if 'limit' in p:
            return repetitions(tc,p,calls)
        if 'depth' in p:
            return depth(tc,p,calls)
        if 'trigger' in p:
            return choice(tc,p,calls)
        if 'items' in p:
            calls.append(machine(tc,p))
            return
        if 'octets' in p:
            calls.append(None)
            x = tc.draw(g.binary(min_size=p['lo'],max_size=p['hi']),name='x')
            calls[-1] = x.hex()
            if 'blob' not in p and 'center' in p:
                tc.target(-abs(int.from_bytes(x,'big')-p['center']),'byte')
            if x.hex()==p.get('octets'):
                raise ValueError(x.hex())
            return
        if 'precision' in p:
            x = tc.draw(g.floats(p['lo'],p['hi'],width=p['precision']),name='x')
            calls.append(x)
            if 'blob' not in p:
                tc.target(p['lo']-x,'gap')
            if x==p['fail_at']:
                raise ValueError(x)
            return
        x = tc.draw(g.integers(p['lo'],p['hi']),name='x')
        calls.append(x)
        if 'goals' in p:
            for label,center in p['goals']:
                if [label,x]!=p.get('omit'):
                    tc.target(-abs(x-center),label)
            tc.assume(x!=p.get('ban'))
            if x==p.get('fail_at'):
                raise ValueError(x)
            return
        if 'bias' in p:
            offset = x-p['lo']
            score = p['increment']*int(offset==p['peak']) if 'peak' in p else offset
            if not p.get('unscored'):
                tc.target(p['bias']+score,'peak')
            tc.assume(offset!=p.get('ban'))
            if offset==p['fail_at']:
                raise ValueError(offset)
            return
        if 'scale' in p:
            return account(tc,p,x)
        if 'explicit' in p:
            if p.get('split') and x==p['explicit']:
                raise IndexError(x)
            raise ValueError(x)
        if x in p.get('allow',[]):
            return
        if 'score' in p:
            score = p['score']*x
            tc.target(score,'reading')
            tc.assume(x!=p.get('ban'))
        elif 'threshold' in p:
            if x >= p['threshold']:
                raise AssertionError(x)
        elif p.get('collapse') or x==p['lo']:
            raise ValueError(x)
        else:
            raise IndexError(x)

    def observe(o):
        if 'scale' in p and isinstance(o,h.InfoObservation):
            lines = [line.strip() for line in o.content.splitlines()
                     if line.strip().startswith(('Statistics','*','- Stopped')) or ' passing,' in line]
            events.append([o.title,lines])
        if isinstance(o,h.TestCaseObservation):
            if 'depth' in p:
                events.append([o.metadata.phase,o.status,o.metadata.data_status,o.metadata.choice_nodes])
                return
            if 'limit' in p:
                events.append([o.metadata.phase,o.status,o.metadata.choice_nodes])
                return
            if 'items' in p or 'trigger' in p or 'restoration' in p:
                events.append([o.metadata.phase,o.status,o.metadata.choice_nodes])
            else:
                events.append([o.metadata.phase,o.status,o.arguments,o.metadata.choice_nodes])
                if p.get('structure') == 'publication':
                    events[-1].extend([len(calls),o.features])
                if 'steps' in p:
                    events[-1].append(o.metadata.choice_spans)
                if 'masking' in p or 'suffix' in p or 'octets' in p or 'goals' in p or 'score' in p or 'precision' in p or 'scale' in p or 'bias' in p:
                    events[-1].append(o.features)

    def hint(blob):
        hints.append(blob)
        return 'saved '+blob

    options = {}
    if 'strict' in p:
        options['nondeterminism_strictness'] = p['strict']
    if 'depth' in p:
        options['suppress_health_check'] = [h.HealthCheck[name] for name in ['too_slow',*p['suppress']]]
        options['unbounded_choices'] = p.get('unbounded',False)
    try:
        with h.observe(observe):
            h.run(prop,seed=p['seed'],test_cases=p['budget'],
                  database=db if 'key' in p else '',database_key=p.get('key'),
                  phases=[h.Phase[x] for x in p['phases']],observability_phases=[h.Phase[x] for x in p.get('visible',h.Phase.__members__)],
                  explicit_cases=[ExplicitCase((p['explicit'],),{})] if 'explicit' in p else (),
                  report_multiple_failures=p.get('multiple',False),
                  stop_on_first_failure=p.get('stop',True),verbosity=h.Verbosity.quiet,
                  reproducer=hint,reproduce_blob=p.get('blob'),**options)
    except (Exception,BaseExceptionGroup) as e:
        if 'structure' in p:
            return dict(calls=calls,events=events,hints=hints,failures=[tree(e)])
        for exc in getattr(e,'exceptions',[e]):
            args = [] if isinstance(exc,h.DidNotReproduce) else [str(x) for x in exc.args]
            if 'depth' in p:
                if getattr(exc,'health_check',None):
                    args = [exc.health_check.name]
                elif isinstance(exc,h.Unsatisfiable):
                    args = []
            failures.append([type(exc).__name__,args])
    result = dict(calls=calls,events=events,hints=hints,failures=failures)
    if 'side' in p:
        result['branches'] = branches
    if 'suffix' in p:
        result['completed'] = completed
    return result


def trace_entries():
    """Collect function entries, including calls on joined producer threads."""
    import inspect
    from collections import defaultdict
    from sys import monitoring

    root = Path(h.__file__).parent
    names = defaultdict(list)
    def register(key,fn):
        if inspect.isfunction(fn):
            code = inspect.unwrap(fn).__code__
            if key not in names[code]:
                names[code].append(key)
    classes = {}
    for module in (h,g,g.temporal):
        for name in module.__all__:
            member = getattr(module,name)
            key = module.__name__+'.'+name
            register(key,member)
            if inspect.isclass(member) and member.__module__.startswith('hegel.'):
                classes.setdefault(member,key)
    for owner,prefix in classes.items():
        for name,member in vars(owner).items():
            if name.startswith('_'):
                continue
            key = prefix+'.'+name
            if isinstance(member,property):
                for action,fn in [('get',member.fget),('set',member.fset),('delete',member.fdel)]:
                    register(key+'.'+action,fn)
            elif isinstance(member,(classmethod,staticmethod)):
                register(key,member.__func__)
            else:
                register(key,member)
    catalog = {}
    keys = {}
    for code,aliases in names.items():
        key = min(aliases)
        keys[code] = key
        lines,start = inspect.getsourcelines(code)
        path = Path(code.co_filename).relative_to(root).as_posix()
        catalog[key] = dict(names=sorted(aliases),file=path,start=start,end=start+len(lines)-1)
    print(json.dumps(catalog),flush=True)
    active = set()
    def entered(code,offset):
        key = keys.get(code)
        if key is None:
            return monitoring.DISABLE
        active.add(key)
    tool = monitoring.PROFILER_ID
    monitoring.use_tool_id(tool,'aufheben-public-history')
    monitoring.register_callback(tool,monitoring.events.PY_START,entered)
    monitoring.set_events(tool,monitoring.events.PY_START)
    return active


def registry(tc,p,calls):
    class Token(int):
        pass

    def unwrap(value: Token):
        return value

    log,values = [],[]
    calls.append([log,values])
    def register(tag,gen):
        def factory(request):
            log.append(tag if request is Token else 'wrong type')
            return gen
        g.register_type_generator(Token,factory)

    x = p['value']
    inner = g.deferred(lambda:g.from_type(Token))
    outer = inner
    for _ in range(p['layers']):
        outer = g.deferred(lambda child=outer:child)
    if p.get('invalid'):
        register('invalid',None)
        for _ in range(p['invalid']):
            _ = outer.label
    register('old',g.integers(x,x).map(Token))
    mode = p['registry']
    if mode.startswith('pair-'):
        class Pair:
            def __init__(self, required:Token, optional:Token=Token(-1)):
                self.parts = [required,optional]
            def __repr__(self):
                return f"Pair{self.parts}"
        make = g.builds if 'build' in mode else g.from_type
        if 'fresh' in mode:
            register('new',g.just(Token(x)))
        pair = make(Pair)
        if 'replace' in mode:
            register('new',g.just(Token(x)))
        values.append(tc.draw(pair,name='pair').parts)
        values.append(tc.draw(g.integers(0,p['hi']),name='tail'))
        if values[-1]==p['goal']:
            raise ValueError(values[-1])
        return
    if mode=='outer':
        _ = outer.label
    elif mode=='inner':
        _ = inner.label
    elif mode=='infer':
        outer = g.builds(unwrap)
    elif mode=='lazy':
        outer = g.deferred(lambda:g.builds(unwrap))
    register('new',g.just(Token(x)))
    for key,gen in [('outer',outer),('inner',inner),('tail',g.integers(0,p['hi']))]:
        values.append(tc.draw(gen,name=key))
    if values[-1]==p['goal']:
        raise ValueError(values[-1])


def picks(tc,p,calls):
    originals = [[p['value']] for _ in range(p['picks'])]
    population = [originals[i] for i in p.get('aliases',range(len(originals)))]
    if 'size' in p:
        gen = g.subsequences(iter(population),min_size=p['size'],max_size=p.get('cap',p['size']))
    else:
        gen = g.permutations(iter(population))
    population.clear()
    if 'mark' in p:
        originals[p['mark']].append(-1)
    row = []
    calls.append(row)
    result = tc.draw(gen,name='picked')
    positions = [next(i for i,item in enumerate(originals) if item is x) for x in result]
    row.extend([result,positions])
    tail = tc.draw(g.integers(0,p.get('limit_tail',9)),name='tail')
    row.append(tail)
    if 'first_alias' in p:
        hit = positions[0]==p['first_alias'] and tail>=p['minimum']
    else:
        hit = [positions,tail]==p['goal']
    if hit:
        raise ValueError(tail)


def fields(tc,p,calls):
    row = []
    calls.append(row)
    x = p['fields']
    a,b = x,str(x)
    if p.get('reverse'):
        a,b = b,a
    if p['kind']=='integer':
        value = g.integers(0,x)
    else:
        value = g.none() if p['kind']=='none' else g.just(x+1)
    for _ in range(p['nullable']):
        value = g.optional(value)
    required = {a:g.none() if p.get('both_null') else g.just(x)}
    extra = {} if p.get('omit') else {b:value}
    if p['required']:
        required.update(extra)
        extra.clear()
    gen = g.fixed_dicts(required,optional=extra)
    for _ in range(p['wrap']):
        gen = g.fixed_dicts({'child':gen})
    result = tc.draw(gen,name='item')
    for _ in range(p['wrap']):
        result = result['child']
    row.append([[key,v] for key,v in result.items()])
    tail = tc.draw(g.booleans(),name='tail')
    row.append(tail)
    if row==p['goal']:
        raise ValueError(tail)


def representatives(tc,p,calls):
    attempts = []
    row = [attempts]
    calls.append(row)
    def project(i):
        attempts.append([i])
        return p['representatives'][i]
    def admit(x):
        ok = type(x).__name__!=p.get('exclude') and x!=p.get('ban')
        attempts[-1].extend([type(x).__name__,x,ok])
        return ok
    count = p.get('count',2)
    if 'replacement' in p:
        gen = g.samples(p['representatives'],min_size=count,max_size=count,replacement=p['replacement'])
    else:
        source = g.sampled_from(range(len(p['representatives']))).map(project).filter(admit)
        constructor = g.frozensets if p.get('freeze') else g.sets
        gen = constructor(source,min_size=count,max_size=count)
    result = tc.draw(gen,name='members')
    ordered = result if isinstance(result,list) else sorted(result)
    members = [[type(x).__name__,x] for x in ordered]
    row.extend([type(result).__name__,members])
    suffix = tc.draw(g.integers(0,p.get('high',9)),name='suffix')
    row.append(suffix)
    if (suffix>=p['threshold'] if 'threshold' in p else [members,suffix]==p['goal']):
        raise ValueError(suffix)


def wrappers(p):
    import inspect
    calls,events,failures = [],[],[]
    def observe(o):
        if isinstance(o,h.InfoObservation):
            events.append([label,'summary' if o.title=='Hegel Statistics' else 'info',o.title])
        elif isinstance(o,h.TestCaseObservation):
            events.append([label,o.metadata.phase,o.status,o.arguments,o.metadata.choice_nodes])

    class Owner:
        pass

    owner = Owner()
    inserted = False
    def check(self,tc,key,*,fail):
        nonlocal inserted
        x = tc.draw(g.integers(0,p['hi']),name='x')
        seen.append([self is receiver,key,x])
        if label=='c' and not inserted:
            h.reproduce_failure(p['wrappers'][2])(c)
            inserted = True
        if x in fail:
            raise ValueError(x)

    decorate = h.test(seed=p['seed'],test_cases=p['budget'],phases=[h.Phase.explicit],
                      database='',report_multiple_failures=False,verbosity=h.Verbosity.quiet)
    h.explicit_test_case(x_1=p['hi']+1)(check)
    a,b = decorate(check),decorate(check)
    h.explicit_test_case(p['hi']+2)(a)
    h.explicit_test_case(p['hi']+3)(check)
    e = decorate(check)
    h.reproduce_failure(p['wrappers'][0])(check)
    c,d = decorate(check),decorate(check)
    h.reproduce_failure(p['wrappers'][1])(c)
    h.explicit_test_case(p['hi']+4)(c)
    for name,fn in [('a',a),('b',b),('c',c),('d',d),('e',e)]:
        setattr(Owner,name,classmethod(fn) if p['class_method'] else fn)
    receiver = Owner if p['class_method'] else owner
    with h.observe(observe):
        for label,mode,fail in p['schedule']:
            fn = getattr(owner,label) if mode=='bound' else vars(Owner)[label]
            if isinstance(fn,classmethod):
                fn = fn.__func__
            args = [receiver] if mode=='positional' else []
            kwargs = dict(key=p['seed'],fail=fail)
            if mode in ('keyword','missing'):
                kwargs['self'] = receiver
            if mode=='missing':
                del kwargs['fail']
            signature = inspect.signature(fn)
            try:
                signature.bind(*args,**kwargs)
                accepted = True
            except TypeError:
                accepted = False
            seen = []
            calls.append([label,str(signature),accepted,seen])
            try:
                fn(*args,**kwargs)
            except Exception as exc:
                failures.append([label,tree(exc)])
    return dict(calls=calls,events=events,failures=failures,hints=[])


def dispatch(p):
    calls,events,hints,failures,trailers = [],[],[],[],[]
    active = None
    class Parent(h.StateMachine):
        steps = p['limit_steps']
        def __init__(self,tc):
            nonlocal active
            if p['entry']=='test':
                active = []
                calls.append(active)
            active.append('init')
            self.n = 0
            if p.get('broken'):
                raise TypeError('constructor')
        @h.rule(name='advance')
        def tick(self,tc):
            active.append('parent')

    class Child(Parent):
        def tick(self,tc):
            self.n += 1
            active.append(self.n)
            if self.n==p.get('visit'):
                raise ValueError(self.n)

    if p['dispatch']=='dual':
        h.invariant(always_run=True,name='verify')(Child.tick)
    elif p['dispatch']=='rename':
        h.rule(name='changed')(Child.tick)

    def body(tc):
        nonlocal active
        active = []
        calls.append(active)
        obj = Child
        if p['entry'] in ('instance','built'):
            obj = Child(tc)
            if p['entry']=='built':
                obj = obj.build_machine(tc)
        if p.get('retry'):
            options = [('steps',1),('bogus',True)]
            if p['retry']=='reverse':
                options.reverse()
            try:
                h.run_state_machine(tc,obj,**dict(options))
            except h.InvalidArgument as exc:
                active.append(str(exc))
        h.run_state_machine(tc,obj)
        if 'suffix' in p:
            x = tc.draw(g.integers(0,9),name='tail')
            active.append(['suffix',x])
            if x==p['suffix']:
                raise ValueError(x)

    def observe(o):
        if isinstance(o,h.TestCaseObservation):
            events.append([o.metadata.phase,o.status,o.arguments,o.metadata.choice_nodes,o.metadata.choice_spans])

    settings = dict(seed=p['seed'],test_cases=p['budget'],database='',phases=[h.Phase.generate],
                    report_multiple_failures=False,stop_on_first_failure=True,verbosity=h.Verbosity.quiet if p.get('retry') else h.Verbosity.normal)
    try:
        with h.observe(observe):
            if p['entry']=='test':
                fn = h.state_machine_test(Child,**settings)
                h.reproduce_failure(p['blob'])(fn)()
            else:
                h.run(body,reproduce_blob=p.get('blob'),reproducer=lambda b:hints.append(b) or 'saved',**settings)
    except Exception as exc:
        failures.append([type(exc).__name__,[] if isinstance(exc,h.DidNotReproduce) else list(map(str,exc.args))])
        for note in getattr(exc,'__notes__',[]):
            trailers.extend(line.strip() for line in note.splitlines() if ' failed:' in line)
    return dict(calls=calls,events=events,hints=hints,failures=failures,trailers=trailers)


def patterns(tc,p,calls):
    import re
    row = []
    calls.append(row)
    mode = p['patterns']
    if mode in ('text','char'):
        chars = g.characters(categories=[],include_characters=p['alphabet'])
        gen = chars if mode=='char' else g.text(chars,min_size=p['length'],max_size=p['length'])
    else:
        pattern = p['pattern']
        if mode=='bytes':
            pattern = pattern.encode('latin1')
        if 'flags' in p:
            pattern = re.compile(pattern,p['flags'])
        gen = g.from_regex(pattern,fullmatch=p.get('full',True),alphabet=p.get('alphabet'))
    x = tc.draw(gen,name='item')
    row.extend([type(x).__name__,x.hex() if isinstance(x,bytes) else x])
    tail = tc.draw(g.integers(0,9),name='tail')
    row.append(tail)
    if row==p['goal']:
        raise ValueError(tail)


def ticks(tc,p,calls):
    import datetime as dt
    row = []
    calls.append(row)
    mode = p['ticks']
    epoch = dt.datetime(1970,1,1,tzinfo=dt.UTC)
    unit = dt.timedelta(microseconds=1)
    low,high = [n*unit for n in p['bounds']]
    if mode=='duration':
        gen = g.temporal.durations(low,high,precision=p['unit'])
    elif mode=='instant':
        gen = g.temporal.instants(epoch+low,epoch+high,precision=p['unit'])
    elif mode=='offset':
        gen = g.temporal.offsets(low,high,granularity=p['unit'])
    else:
        gen = g.integers(*p['bounds'])
    x = tc.draw(gen,name='reading')
    if mode=='instant':
        x -= epoch
    if mode=='offset':
        x = x.utcoffset(None)
    row.append(x if mode=='integer' else x//unit)
    row.append(tc.draw(g.integers(0,9),name='tail'))
    if row==p['goal']:
        raise ValueError(row[-1])


def calendar(tc,p,calls):
    import datetime as dt
    row = []
    calls.append(row)
    mode = p['calendar']
    if mode=='date':
        a,b = map(dt.date.fromisoformat,p['window'])
        gen = g.temporal.dates(a,b,weekdays=p.get('weekdays'),months=p.get('months'))
    else:
        a,b = map(dt.time.fromisoformat,p['window'])
        zone = dt.timezone(dt.timedelta(minutes=p['minutes']))
        zones = {'fixed':lambda:g.just(zone),
                 'offset':lambda:g.temporal.offsets(zone.utcoffset(None),zone.utcoffset(None),granularity='hours'),
                 'invalid':lambda:g.just(7)}
        gen = g.temporal.times(a,b,precision=p['unit'],zones=zones.get(p.get('zone'),lambda:None)())
    x = tc.draw(gen,name='item')
    row.append(x.isoformat())
    row.append(tc.draw(g.integers(0,9),name='tail'))
    if row==p['goal']:
        raise ValueError(row[-1])


def rendering(p):
    calls,events,hints,failures,trailers = [],[],[],[],[]
    def body(tc):
        row = []
        calls.append(row)
        if 'sequences' in p:
            return sequences(tc,p,row)
        if 'loading' in p:
            return loading(tc,p,row)
        if 'annual' in p:
            return annual(tc,p,row)
        if 'layout' in p:
            return layout(tc,p,row)
        if 'workers' in p:
            return workers(tc,p,row)
        if 'sources' in p:
            return sources(tc,p,row)
        if 'civil' in p:
            return civil(tc,p,row)
        if 'internet' in p:
            return internet(tc,p,row)
        if 'addresses' in p:
            return addresses(tc,p,row)
        if 'alternatives' in p:
            return alternatives(tc,p,row)
        def show(x,printer):
            row.append(['show',x])
            if p.get('broken'):
                raise LookupError(x)
            printer.text(f'SRC{x}')
        def add(x):
            row.append(['add',x])
            return x+p['k']
        @h.composite
        def nested(tc,src):
            return add(tc.draw(src))
        src = g.integers(0,9).print_with(show)
        mode = p['rendering']
        gen = src.map(add)
        if mode=='nested':
            gen = nested(src)
        elif mode!='map':
            gen = gen.print_as_call('add')
            if mode=='repr':
                gen = gen.print_as_repr()
        if mode.startswith('bare'):
            class Bare(h.Generator):
                label = 42
                def __repr__(self):
                    return 'Bare()'
                def do_draw(self,tc):
                    row.append('entered')
                    return tc.draw_silent(src)
            raw = Bare()
            gen = nested(raw.print_as_repr() if mode=='bare-fixed' else raw)
            if mode=='bare-outer':
                gen = gen.print_as_repr()
        try:
            value = tc.draw_silent(gen) if mode in ('silent','bare-silent') else tc.draw(gen,name='item')
            row.append(value)
        except LookupError as exc:
            if not p.get('recover'):
                raise
            row.append(['caught',str(exc)])
        tail = tc.draw(g.integers(0,9),name='tail')
        row.append(tail)
        if tail==p['goal']:
            raise ValueError(tail)
    def observe(o):
        if isinstance(o,h.TestCaseObservation):
            events.append([o.metadata.phase,o.status,o.arguments,o.metadata.choice_nodes,o.representation])
    try:
        with h.observe(observe):
            h.run(body,seed=p['seed'],test_cases=p['budget'],database='',phases=[h.Phase.generate],
                  suppress_health_check=[h.HealthCheck.filter_too_much] if p.get('suppress') else [],
                  report_multiple_failures=False,stop_on_first_failure=True,
                  verbosity=h.Verbosity.quiet if p.get('quiet') else h.Verbosity.normal,
                  reproduce_blob=p.get('blob'),reproducer=lambda b:hints.append(b) or 'saved')
    except Exception as exc:
        failures.append([type(exc).__name__,[] if isinstance(exc,h.DidNotReproduce) else list(map(str,exc.args))])
        trailers.extend(getattr(exc,'__notes__',[]))
    if 'workers' in p:
        import re
        def stable(text):
            return re.sub(r'(?m)^\[worker (\d+) \+\d+\.\d{3}ms\]',r'[worker \1]',text)
        for event in events:
            event[-1] = stable(event[-1])
        trailers = list(map(stable,trailers))
    return dict(calls=calls,events=events,hints=hints,failures=failures,trailers=trailers)


def alternatives(tc,p,row):
    def branch(x):
        row.append(['branch',x])
        return x
    def choices(items):
        for i,item in enumerate(items):
            row.append(['yield',i])
            yield item
        row.append('end')
    mode = p['alternatives']
    if mode not in ('empty','filtered','reject'):
        a,b,c = [g.just(p['k']+i).map(branch) for i in range(3)]
    if mode not in ('flat','group','duplicate','empty'):
        empty = g.nothing()
    if mode=='flat':
        gen = g.one_of(a,b,c)
    elif mode=='group':
        gen = (a|b).print_as_repr() | c
    elif mode=='singleton':
        gen = g.one_of(empty,b,empty)
        row.append(gen is b)
    elif mode=='deferred':
        def resolve():
            row.append('resolve')
            return empty
        gen = g.one_of(g.deferred(resolve),b,c)
    elif mode=='filtered':
        gen = empty.print_as_repr() | empty.print_as_repr()
    elif mode=='reject':
        gen = g.one_of(empty,empty)
    elif mode=='invalid':
        gen = g.one_of(choices([empty,42,a]))
    elif mode=='empty':
        gen = g.one_of(choices([]))
    elif mode=='wrapped':
        gen = g.one_of(a,empty.map(branch),c)
    elif mode=='duplicate':
        gen = g.one_of(a,a,c)
    elif mode=='iterator':
        gen = g.one_of(choices([a,empty,b|c]))
    else:
        assert mode=='nested'
        gen = (a|empty) | (empty|(b|c))
    value = tc.draw(gen,name='item')
    row.append(value)
    tail = tc.draw(g.integers(0,9),name='tail')
    row.append(tail)
    if [value,tail]==p['goal']:
        raise ValueError(tail)


def addresses(tc,p,row):
    if p.get('prefix'):
        row.append(tc.draw(g.booleans(),name='flag'))
    import ipaddress
    if p['addresses']=='uuid':
        gen = g.uuids(version=p.get('v'),allow_nil=p.get('nil',False))
    else:
        net = p.get('net')
        if p.get('object'):
            net = ipaddress.ip_network(net)
        gen = g.ip_addresses(v=p.get('v'),network=net)
    value = tc.draw(gen,name='item')
    row.extend([type(value).__name__,str(value),int(value),value.version])
    row.append(tc.draw(g.integers(0,9),name='tail'))
    if row[-3:]==p['goal']:
        raise ValueError(row[-1])


def internet(tc,p,row):
    mode = p['internet']
    if mode=='domain':
        gen = g.domains(max_length=p['limit'])
    elif mode=='email':
        gen = g.emails()
    elif mode=='parts':
        local = tc.draw(g.text('a',min_size=p['size'],max_size=p['size']))
        gen = g.domains()
    elif mode=='url':
        gen = g.urls()
    else:
        raise ValueError(mode)
    row.append(tc.draw(gen,name='item'))
    if mode=='parts':
        row[0] = local+'@'+row[0]
    row.append(tc.draw(g.integers(0,9),name='tail'))
    if row==p['goal'] or (p.get('require_dot') and '.' not in row[0]):
        raise ValueError(row[-1])


def civil(tc,p,row):
    t = g.temporal
    if 'units' in p:
        gen = t.spans(sign=p['sign'],**{name:tuple(bounds) for name,bounds in p['units']})
        span = tc.draw(gen,name='span')
        row.extend([list(vars(span).values()),repr(span),str(span)])
    if 'names' in p:
        source = t.ZoneSource.bundled() if p.get('bundled') else None
        opts = dict(names=p['names'],source=source,allow_links=p.get('links',True))
        gen = t.zones(**opts) if p.get('zone') else t.zone_names(**opts)
        zone = tc.draw(gen,name='zone')
        row.append(zone.key if p.get('zone') else zone)
    row.append(tc.draw(g.integers(0,p.get('maximum',9)),name='tail'))
    if p.get('goal') is None or row==p['goal']:
        raise ValueError(row[-1])


def sources(tc,p,row):
    import datetime as dt
    from zoneinfo import ZoneInfo
    t = g.temporal
    original = t.default_zone_source()
    empty = t.ZoneSource()
    empty.version = p['version']
    mode = p['sources']
    try:
        if mode=='links':
            prior = t.ZoneSource()
            prior.version = p['version']
            for source,name,alias in [(prior,'Test/A','Test/B'),(empty,'Test/B','Test/A')]:
                source.add_zone(name,t.ZoneData(t.ZoneType(dt.timedelta())))
                source.add_link(alias,name)
            row.append(t.set_default_zone_source(prior) is original)
            gen = t.zone_names(allow_links=False)
            row.append(t.set_default_zone_source(empty) is prior)
            if p['select']=='explicit':
                gen = t.zone_names(names=['Test/A'])
            elif p['select']!='old':
                gen = t.zone_names(allow_links=p['select']=='include')
            row.append(tc.draw(gen,name='item'))
        elif mode in ('snapshot','extended','replacement'):
            def add(source,name,offset):
                kind = t.ZoneType(dt.timedelta(hours=offset),False,'X')
                source.add_zone(name,t.ZoneData(kind))
            prior = t.ZoneSource()
            add(prior,'Test/B',1)
            row.append(t.set_default_zone_source(prior) is original)
            old = t.zone_names()
            add(prior,'Test/A',3)
            add(empty,'Test/C',-2)
            row.append(t.set_default_zone_source(empty) is prior)
            if mode=='extended':
                gen = t.zone_names(source=prior)
            elif mode=='replacement':
                gen = t.zone_names()
            else:
                gen = old
            row.append(tc.draw(gen,name='item'))
        elif mode in ('identity','invalid','version'):
            row.append(t.set_default_zone_source(empty) is original)
            if mode=='invalid':
                try:
                    t.set_default_zone_source(None)
                except h.InvalidArgument as exc:
                    row.append(str(exc))
            row.append(t.default_zone_source().version)
            if mode=='version':
                row.append(t.tzdb_version())
        else:
            def build(source=None):
                if p.get('stamp'):
                    wall = dt.datetime(2000,1,1,p['hour'])
                    zones = g.just(None if p.get('naive') else ZoneInfo('UTC'))
                    return t.zoned_datetimes(wall,wall,precision='hours',zones=zones,source=source)
                return t.zone_names(names=['UTC'],source=source)
            if mode=='before':
                gen = build()
            row.append(t.set_default_zone_source(empty) is original)
            if mode!='before':
                gen = build(original if mode=='override' else None)
            if mode=='repair':
                empty.add_zone('UTC',t.ZoneData(t.ZoneType(dt.timedelta())))
            if mode=='restore':
                row.append(t.set_default_zone_source(original) is empty)
            value = tc.draw(gen,name='item')
            row.append(value.isoformat() if p.get('stamp') else value)
    finally:
        previous = t.set_default_zone_source(original)
        row.append([previous is empty,t.default_zone_source() is original])
    row.append(tc.draw(g.integers(0,9),name='tail'))
    if p.get('goal') is None or row==p['goal']:
        raise ValueError(row[-1])


def workers(tc,p,row):
    if 'bad' in p:
        try:
            tc.set_worker(p['bad'])
        except h.InvalidArgument as exc:
            row.append(str(exc))
    left = tc.clone()
    if 'index' in p:
        tc.set_worker(p['index'])
    right = tc.clone()
    if 'next' in p:
        tc.set_worker(p['next'])
    if p.get('invalid'):
        try:
            right.set_worker(True)
        except h.InvalidArgument as exc:
            row.append(str(exc))
    if p['workers']=='digits':
        for name in p['schedule']:
            worker = dict(L=left,R=right,P=tc)[name]
            if p.get('notes'):
                worker.note(name)
            row.append(worker.draw(g.integers(0,9),name='x'))
    else:
        pool = h.ConcurrentPool(tc) if p['workers']=='shared' else h.Pool(tc)
        for value,worker in zip(p['items'],(left,right),strict=True):
            pool.add(value,worker)
        if 'filter' in p:
            tried = []
            row.append(tried)
            def accept(value):
                tried.append(value)
                if len(tried)==2 and p['filter']=='error':
                    raise LookupError(value)
                return len(tried)==2 and p['filter']=='take'
            try:
                left.draw(pool.values_consumed().filter(accept),name='accepted')
            except LookupError:
                pass
            row.append(len(pool))
        for op in p['schedule']:
            worker = left if op.islower() else right
            gen = pool.values_consumed() if op.lower()=='c' else pool.values_reusable()
            x = worker.draw(gen,name='x')
            row.append([x,len(pool),pool.is_empty])
        row.append(tc.draw(g.integers(0,9),name='tail'))
    if p.get('goal') is None or row==p['goal']:
        raise ValueError(row[-1])


def command(p,db):
    from unittest.mock import patch
    import contextlib
    import io
    version = h.engine_version()
    if version!=('aufheben-python-dev' if sys.flags.no_site else '0.53.8'):
        raise ValueError(('unexpected engine version',version))
    def body(tc):
        row = []
        calls.append(row)
        def show(x,printer):
            row.append(['show',x])
            h.pretty_print([x,p['k']],printer)
        def add(x):
            row.append(['add',x])
            return x+p['k']
        gen = g.integers(0,9).print_with(show)
        if p.get('raw'):
            gen = gen.print_as_call('add')
        else:
            gen = gen.map(add).print_as_call('add')
        if p.get('outer'):
            gen = gen.print_with(show)
        if p.get('plain'):
            gen = gen.print_as_repr()
        x = tc.draw(gen,name='item')
        row.append(x)
        if x in p['fail']:
            raise ValueError(x)

    def observe(o):
        if isinstance(o,h.TestCaseObservation):
            events.append([o.metadata.phase,o.status,o.arguments,o.metadata.choice_nodes,o.representation])
    def failure(exc):
        if isinstance(exc,BaseExceptionGroup):
            return [type(exc).__name__,exc.message,[failure(child) for child in exc.exceptions]]
        return [type(exc).__name__,list(map(str,exc.args)),getattr(exc,'__notes__',[])]

    settings = h.Settings(seed=p['seed'],test_cases=p['budget'],database=None,phases=[h.Phase.generate],
                          print_blob=True,report_multiple_failures=False,stop_on_first_failure=True)
    fn = h.main(settings=settings)(body)
    for blob in p.get('decorators',[]):
        fn = h.reproduce_failure(blob)(fn)
    def invoke(argv):
        nonlocal calls,events
        calls,events,hints,failures = [],[],[],[]
        stream,stdout = io.StringIO(),io.StringIO()
        try:
            with h.observe(observe),contextlib.redirect_stderr(stream),contextlib.redirect_stdout(stdout):
                fn(argv)
        except (Exception,SystemExit) as exc:
            failures.append(failure(exc))
            for line in getattr(exc,'__notes__',[]):
                if line.startswith('rerun with: --failure-blob '):
                    hints.append(line.split()[-1])
        return dict(calls=calls,events=events,hints=hints,failures=failures,output=stream.getvalue(),stdout=stdout.getvalue())

    calls,events = [],[]
    with contextlib.chdir(db),patch.dict(os.environ,COLUMNS='80'):
        result = invoke(p['argv'])
        if p.get('retry'):
            result['retry'] = invoke([])
    return result


def layout(tc,p,row):
    doc = h.Document(max_width=p['width'])
    printer = doc.printer
    slots = []
    def write(x,out):
        row.append(x)
        with out.speculate() as outer:
            with out.group('(',')'):
                out.repr(x)
                out.separator()
                with out.speculate() as inner:
                    slot = out.deferred()
                    for _ in range(p['depth']):
                        slot = slot.deferred()
                    slots.append(slot)
                    inner.commit()
            if p['layout']=='commit':
                outer.commit()
        outer.commit()
    gen = g.booleans().print_with(write).filter(lambda x: x or p.get('first'))
    value = tc.draw_and_print(gen,printer)
    row.append([slot.should_print for slot in slots])
    for i in reversed(range(len(slots))):
        slots[i].text(str(i)+p['padding'])
    text = doc.finish()
    row.append(text)
    row.append([printer.should_print]+[slot.should_print for slot in slots])
    for slot in slots if p.get('late',True) else ():
        slot.text('late')
    row.append(doc.finish())
    tail = tc.draw(g.booleans(),name='tail')
    row.append(tail)
    if p.get('goal') is None or [value,text,tail]==p['goal']:
        raise ValueError(tail)


def profiles(p):
    S = h.Settings
    before = S()
    S.register_profile('source',seed=p['seed'],test_cases=p['budget'],database=None,
                       phases=[h.Phase.generate],print_blob=True,report_multiple_failures=False,
                       stop_on_first_failure=True)
    S.set_default_profile('source')
    try:
        saved = S()
        S.register_profile('derived',test_cases=p['budget']+1)
        def body(tc):
            def show(x,printer):
                prints.append(x)
                printer.text(p['label']+str(x))
            x = tc.draw(g.integers(0,9).print_with(show),name='item')
            calls.append(x)
            if x in p['fail']:
                raise ValueError(x)
        opts = dict(settings=saved) if p.get('fixed') else {}
        if p.get('override'):
            opts['seed'] = p['seed']
        cli = 'cli' in p
        fn = (h.main if cli else h.test)(**opts)(body)
        if 'blob' in p:
            fn = h.reproduce_failure(p['blob'])(fn)
        def observe(o):
            if isinstance(o,h.TestCaseObservation):
                events.append([o.metadata.phase,o.status,o.arguments,o.metadata.choice_nodes,o.representation])
        def invoke():
            calls.clear()
            prints.clear()
            events.clear()
            errors = []
            h.add_observability_callback(observe)
            try:
                try:
                    fn(['--profile',p['cli']]) if cli else fn()
                except Exception as exc:
                    errors.append([type(exc).__name__,list(map(str,exc.args)),getattr(exc,'__notes__',[])])
            finally:
                h.remove_observability_callback(observe)
            return [calls.copy(),events.copy(),errors,prints.copy()]
        calls,events,prints = [],[],[]
        initial = invoke() if p.get('twice') else None
        S.register_profile('source',saved,seed=p['other'],test_cases=1,**p.get('changes',{}))
        problems = []
        try:
            if p.get('action')=='invalid':
                S.register_profile('source',saved,test_cases=-1)
            elif p.get('action')=='unknown':
                S.set_default_profile('absent')
            elif p.get('action')=='switch':
                S.set_default_profile('derived')
        except h.InvalidArgument as exc:
            problems.append([type(exc).__name__,str(exc)])
        def fields(v):
            return [v.seed,v.test_cases]
        state = [fields(v) for v in (saved,S.from_profile('source'),S.from_profile('derived'),S())]
        final = invoke()
    finally:
        S.set_default_profile(None)
    return dict(initial=initial,state=state,problems=problems,calls=final[0],events=final[1],
                failures=final[2],prints=final[3],reset=fields(S())==fields(before))


def journal(p,db):
    from concurrent.futures import ThreadPoolExecutor
    from contextlib import chdir, nullcontext
    from dataclasses import asdict
    from datetime import datetime, timezone
    import threading

    calls, failures, hints, events, totals = [], [], [], [], []
    mode = p['journal']
    joined = mode in ('parent','joined')
    destination = {'default':True,'literal':'disabled','empty':''}.get(mode,Path('nested/log'))
    root = Path('.hegel/observed') if destination is True else Path(destination)
    dates = True

    def lines(kind):
        nonlocal dates
        rows = []
        for path in sorted(root.glob('*_'+kind+'.jsonl')):
            for line in path.read_text(encoding='utf-8').splitlines(keepends=True):
                row = json.loads(line)
                day = datetime.fromtimestamp(row['run_start'],timezone.utc).date()
                dates &= path.name==f'{day}_{kind}.jsonl' and line.endswith('\n')
                rows.append(row)
        return rows

    def stage(name,mask,disk,blob=None):
        owner = threading.get_ident()
        cases, summaries = [], []
        def body(tc):
            x = tc.draw(g.integers(0,p['hi']),name='x')
            calls.append([name,x])
            tc.event('é-'+name)
            if name!='repair':
                raise ValueError(x)
        def observe(o,*ids):
            if threading.get_ident()!=owner or (ids and ids!=(owner,)):
                events.append('wrong thread')
            events.append([name,o.type,len(lines('testcases')),len(lines('info'))])
            data = asdict(o)
            if isinstance(o,h.TestCaseObservation):
                data['metadata'] = o.metadata.to_json()
                cases.append(json.loads(json.dumps(data)))
                o.features['listener-only'] = 'mutation'
            else:
                summaries.append(data)
        # In the parent-only schedule the thread that owns the run has no listener.
        def run():
            nonlocal owner
            owner = threading.get_ident()
            try:
                h.run(body,seed=p['seed'],test_cases=p['budget'],database=None,database_key=name,
                      phases=['generate'],observability=destination if disk else False,
                      observability_phases=mask,reproduce_blob=blob,verbosity=h.Verbosity.quiet,
                      reproducer=lambda b:hints.append(b) or 'saved '+b)
            except Exception as exc:
                failures.append(tree(exc))
        with h.observe(observe,all_threads=mode=='joined') if mode!='alone' else nullcontext():
            if joined:
                with ThreadPoolExecutor(max_workers=1) as pool:
                    pool.submit(run).result()
            else:
                run()
        stored = lines('testcases')
        infos = lines('info')
        here = [row for row in stored if row['property']==name]
        summaries_here = [row for row in infos if row['property']==name]
        equal = here==cases and summaries_here==summaries
        times = {row['run_start'] for row in here+summaries_here}
        totals.append([len(stored),len(infos),equal,len(times)])

    with TemporaryDirectory(dir=db) as work, chdir(work):
        stage('record',[] if mode=='reverse' else ['generate'],mode!='enable')
        stage('again',['generate'] if mode=='reverse' else [],mode!='disable')
        stage('hit',['generate'],True,p['tape'])
        stage('repair',['generate'],True,p['tape'])
        stored = [[row['property'],row['metadata']['phase'],row['features'],
                   row['metadata']['reproduction_blob']] for row in lines('testcases')]
        titles = [[row['property'],row['title']] for row in lines('info')]
    return dict(calls=calls,failures=failures,hints=hints,events=events,totals=totals,
                stored=stored,titles=titles,dates=dates)


def wire(p,db):
    calls,events,raw,failures,info = [],[],[],[],[]
    def body(tc):
        x = tc.draw(g.integers(p.get('lo',0),p.get('hi',3)),name='x')
        calls.append(x)
        tc.note(p['label']+str(x))
        if 'signed' in p:
            score = {'both':abs(x),'positive':x,'negative':-x}[p['signed']]
            if score>=p['goal']:
                raise ValueError(x)
            return
        for condition in [True]*p['checks']+[x>0]:
            tc.assume(condition)
        if x>=p['goal']:
            raise ValueError(x)
    def observe(o):
        if not isinstance(o,h.TestCaseObservation):
            info.append(o.title)
            return
        m = o.metadata
        data = json.loads(json.dumps(m.to_json()))
        raw.append(data)
        counts = list(data['predicates'].values())
        site = list(data['predicates'])
        identity = (data.get('sys.argv')==sys.argv and data.get('os.getpid()')==os.getpid()
                    and 'sys_argv' not in data and 'os_getpid' not in data)
        events.append([o.status,identity,len(site)==1 and site[0].startswith('assume() in body (line '),
                       counts,{k:data[k] for k in ('notes','phase','data_status','reproduction_blob',
                                                    'choice_nodes','choice_spans','shrink') if k in data}])
    with TemporaryDirectory(dir=db) as directory:
        options = dict(seed=p['seed'],test_cases=p['budget'],database=False,report_multiple_failures=False,
                       phases=['generate','shrink'],observability_phases=p['observe'],
                       observability=directory if p['disk'] else False)
        fn = h.test(**options)(body)
        if 'blob' in p:
            fn = h.reproduce_failure(p['blob'])(fn)
        h.add_observability_callback(observe)
        try:
            fn()
        except Exception as exc:
            failures.append([type(exc).__name__,list(exc.args) if isinstance(exc,ValueError) else []])
        finally:
            h.remove_observability_callback(observe)
        def lines(kind):
            return [json.loads(line) for f in sorted(Path(directory).rglob('*_'+kind+'.jsonl'))
                    for line in f.read_text().splitlines()]
        stored = [row['metadata'] for row in lines('testcases')]
        titles = [row['title'] for row in lines('info')]
    if 'ordinals' in p:
        steps,hints,opposite = [],[],[]
        for status,_,_,_,data in events:
            if 'signed' in p and data.get('phase') and data['choice_nodes'][0]['value']==-p['goal']:
                opposite.append(data.get('reproduction_blob'))
            if data.get('phase')=='shrink':
                steps.append([data['choice_nodes'][0]['value'],status,data.get('shrink')])
            elif not data.get("phase"):
                hints.append(data.get('reproduction_blob'))
        result = dict(calls=calls,failures=failures,events=steps,hints=hints)
        if 'signed' in p:
            result['opposite'] = opposite
        return result
    return dict(calls=calls,failures=failures,events=events,info=info,
                files=[len(stored),stored==raw,len(titles),titles==info])


def partitions(p):
    from contextlib import suppress
    class Alarm(BaseException):
        pass
    calls,failures = [],[]
    def body(tc):
        x = tc.draw(g.integers(0,9),name='x')
        calls.append(x)
        if x not in p['fail']:
            return
        if x!=p['special']:
            raise ValueError(x)
        mode = p['mode']
        if mode=='alarm':
            raise Alarm(x)
        if mode=='plain':
            raise LookupError(x)
        if mode in ('reject','mixed'):
            try:
                tc.reject()
            except h.AssumeFailed as signal:
                leaves = [signal]
                if mode=='mixed':
                    leaves.append(ValueError(x))
        else:
            leaves = [Alarm(x),ValueError(x)]
        group = h.MultipleFailures('inner',leaves)
        for i in range(p['depth']):
            group = h.MultipleFailures(str(i),[group])
        raise group

    leaves_seen = []
    def describe(e):
        if e is None:
            return None
        notes = getattr(e,'__notes__',[])
        if isinstance(e,BaseExceptionGroup):
            return [type(e).__name__,isinstance(e,Exception),e.message,list(notes),
                    [describe(c) for c in e.exceptions]]
        if not any(e is leaf for leaf in leaves_seen):
            leaves_seen.append(e)
        index = next(i for i,leaf in enumerate(leaves_seen) if leaf is e)
        return [type(e).__name__,isinstance(e,Exception),list(e.args),list(notes),index]

    split = subgroup = remaining = None
    try:
        h.run(body,seed=p['seed'],test_cases=p['budget'],database=False,
              reproduce_blob=p['tapes'],report_multiple_failures=p['multiple'])
    except (h.MultipleFailures,Alarm,ValueError,LookupError,h.DidNotReproduce) as error:
        failures.append(describe(error))
        if isinstance(error,h.MultipleFailures):
            error.add_note('outer')
            select = dict(alarm=Alarm,value=ValueError,reject=h.AssumeFailed)[p['select']]
            split = [describe(part) for part in error.split(select)]
            subgroup = describe(error.subgroup(select))
            try:
                with suppress(select):
                    raise error
            except h.MultipleFailures as residue:
                remaining = describe(residue)
    return dict(calls=calls,failures=failures,split=split,subgroup=subgroup,remaining=remaining)


def annual(tc,p,row):
    import datetime as dt
    t = g.temporal
    delta = dt.timedelta
    x = tc.draw(g.integers(0,9),name='x')
    row.append(x)
    std = t.ZoneType(delta(seconds=p['base']),False,'STD')
    dst = t.ZoneType(delta(seconds=p['base']+p['shift']),True,'DST')
    if 'bad_rule' in p:
        bad = p['bad_rule']
        if bad=='julian':
            t.RuleDate.julian(0)
        elif bad=='zero':
            t.RuleDate.zero_based(366)
        elif bad=='weekday':
            t.RuleDate.month_week_day(10,5,7)
        else:
            t.RuleDate.julian(60,delta(hours=167,seconds=1))
        return
    def rule(mode):
        clock = delta(seconds=p['start'])
        start = t.RuleDate.julian(60,clock) if mode=='julian' else t.RuleDate.zero_based(59,clock)
        end = t.RuleDate.month_week_day(10,5,p['weekday'],delta(seconds=p['end']))
        return t.ZoneRule(std,dst,start,end)
    name = 'Test/Annual'
    source = t.ZoneSource()
    def install(mode,transitions=()):
        data = t.ZoneData(std,transitions,rule=rule(mode))
        source.add_zone(name,data)
    def read():
        wall = dt.datetime.fromisoformat(p['wall']).replace(fold=(x+p['flip'])%2)
        result = source.resolve(name,wall)
        local = source.offset_at(name,result.instant)
        row.append([result.kind,int(result.offset_before.total_seconds()),int(result.offset_after.total_seconds()),
                    result.instant.isoformat(),int(local.offset.total_seconds()),local.is_dst,local.abbreviation])
        return result.kind
    install(p['annual'])
    kind = read()
    if p.get('replace'):
        if p.get('invalid'):
            try:
                install('zero',[(0,std),(0,dst)])
            except h.InvalidArgument as exc:
                row.append([type(exc).__name__,str(exc)])
            read()
        install('zero')
        kind = read()
        if p.get('restore'):
            install('julian')
            kind = read()
    if kind==p['goal']:
        raise ValueError(x)


def loading(tc,p,row):
    import datetime as dt
    import struct
    import zoneinfo
    t = g.temporal
    x = tc.draw(g.integers(0,9),name='x')
    row.append(x)
    name,alias = 'Test/Key','Test/Alias'
    target = alias if p.get('alias') else name
    value = t.ZoneType(dt.timedelta(seconds=p['offset']),False,'FIX')
    old = t.ZoneType(dt.timedelta(0),False,'OLD')
    def tzif():
        header = b'TZif2'+bytes(15)+struct.pack('>6I',0,0,0,0,1,4)
        block = header+struct.pack('>iBB',p['offset'],0,0)+b'FIX\0'
        return block*2+b'\n\n'
    def probe(when):
        row.append(['probe',when])
        return value
    def after(when):
        row.append(['after',when])
        return None
    oracle = t.ZoneOracle(probe,first_year=2000,last_year=2000,after='hold',next_transition=after)
    mode = p['loading']
    source = t.ZoneSource()
    issue = ValueError('busy')
    def first(key):
        row.append(['first',key])
        if key==alias:
            return name
        if mode=='positive':
            return t.ZoneData(old)
        if mode=='raise':
            raise issue
        return None
    def second(key):
        row.append(['second',key])
        return {'oracle':oracle,'bytes':tzif(),'fields':t.ZoneData(value)}[p['data']]
    def read(year):
        try:
            zone = source.offset_at(target,dt.datetime(year,1,1,x,tzinfo=dt.UTC))
        except h.InvalidArgument as exc:
            row.append(['error',str(exc),exc.__cause__ is issue])
            return None
        offset = int(zone.offset.total_seconds())
        row.append(['read',year,offset,zone.is_dst,zone.abbreviation])
        return offset
    if mode=='version':
        previous = zoneinfo.TZPATH
        with TemporaryDirectory() as directory:
            try:
                zoneinfo.reset_tzpath([directory])
                source = t.ZoneSource.zoneinfo()
                version = Path(directory)/'+VERSION'
                version.write_text('release-'+str(x))
                row.append(source.version)
                version.write_text('next')
                row.append(source.version)
                row.append(t.ZoneSource.zoneinfo().version)
            finally:
                zoneinfo.reset_tzpath(previous)
        result = row[-1]
    else:
        if mode=='eager':
            if p['data']=='bytes':
                source.add_tzif(name,tzif())
            else:
                source.add_oracle(name,oracle)
        else:
            if p.get('declare'):
                source.declare([target])
            source.set_loader(first)
            for _ in range(p['attempts']):
                read(2000)
            source.set_loader(second)
        row.append('ready')
        read(1950)
        source.set_loader(None)
        result = read(2050)
        if p.get('overwrite'):
            source.add_zone(name,t.ZoneData(value))
            result = read(2050)
    if result==p['goal']:
        raise ValueError(x)


def sequences(tc,p,row):
    doc = h.Document(max_width=p['width'])
    sink = h.PrettyPrinter.noop() if p['sequences']=='noop' else doc.printer
    if 'wrapped' in p:
        class Bare(h.Generator):
            def do_draw(self,tc):
                bit = tc.draw_silent(g.booleans())
                row.append(['draw',bit])
                return bit
        class Pair(h.Generator):
            def do_draw_and_print(self,tc,out):
                def show(bit,q):
                    row.append(['show',bit])
                    q.repr(bit)
                def item(q,i):
                    row.append(['item',i,q.should_print])
                    gen = Bare()
                    if i==0 or p['wrapped']:
                        gen = gen.print_with(show)
                    tc.draw_and_print(gen,q.deferred())
                out.seq('[',']',range(2),item)
        try:
            if p['sequences']=='silent':
                tc.draw_silent(Pair())
            else:
                tc.draw_and_print(Pair(),sink)
        except h.NotPrintable:
            row.append('NotPrintable')
        row.append(doc.finish())
        tail = tc.draw_silent(g.booleans())
        row.append(tail)
        if tail==p['goal']:
            raise ValueError(tail)
        return
    def write(value,out):
        row.append(['write',value,out.should_print])
        def item(q,i):
            row.append(['item',i,q.should_print])
            q.text(str(i))
            if i==value:
                q.shift_indent(p['indent'])
                with q.speculate() as spec:
                    q.comment('note')
                    if p['keep']:
                        spec.commit()
            else:
                q.shift_indent(-p['indent'])
                q.if_break('!')
        with out.group('(',')'):
            out.seq('[',']',iter([value,value+1]),item)
            out.separator()
            out.text(p['suffix'])
            out.if_break('?')
    gen = g.integers(0,9).print_with(write)
    value = tc.draw_silent(gen) if p['sequences']=='silent' else tc.draw_and_print(gen,sink)
    text = doc.finish()
    row.extend([value,text])
    if text==p['goal']:
        raise ValueError(value)


def gates(p):
    phases = h.Phase.all()-{h.Phase[name] for name in p['omit']}
    suppressed = h.HealthCheck.all()-{h.HealthCheck[name] for name in p['enable']}
    calls = []
    def body(tc):
        x = tc.draw(g.integers(0,p['hi']),name='x')
        calls.append(x)
        if x==p['explicit']:
            if fail in ('example','both'):
                raise LookupError(x)
            return
        tc.assume(x==wanted)
        if fail in ('draw','both'):
            raise ValueError(x)
    fn = h.test(seed=p['seed'],test_cases=p['budget'],database=False,phases=phases,
                suppress_health_check=suppressed,report_multiple_failures=p['multi'],print_blob=True)(body)
    h.explicit_test_case(p['explicit'])(fn)
    if 'blob' in p:
        h.reproduce_failure(p['blob'])(fn)
    def failure(exc):
        if isinstance(exc,BaseExceptionGroup):
            return [type(exc).__name__,[failure(c) for c in exc.exceptions]]
        args = [] if isinstance(exc,h.DidNotReproduce) else list(map(str,exc.args))
        return [type(exc).__name__,args,getattr(exc,'__notes__',[])]
    def invoke():
        calls.clear()
        failures,cause = [],None
        try:
            fn()
        except Exception as exc:
            failures.append(failure(exc))
            if exc.__cause__:
                cause = failure(exc.__cause__)
        return dict(calls=calls.copy(),failures=failures,cause=cause)
    wanted,fail = p['schedule'][0]
    result = invoke()
    wanted,fail = p['schedule'][1]
    result['retry'] = invoke()
    result['settings'] = [sorted(v.name for v in s) for s in (phases,suppressed)]
    return result


def float_replay(p):
    import contextlib
    import io
    import struct

    class Matched(Exception):
        pass

    calls = []
    def body(tc):
        row = []
        calls.append(row)
        value, bit = tc.draw(gen)
        row.extend([struct.pack('>d', value).hex(), bit])
        if (value < p.get('threshold',0)) == p['negative']:
            raise Matched()

    with contextlib.redirect_stderr(io.StringIO()):
        try:
            bounds = next(p[key] for key in ('ceilings','floors','specials') if key in p)
            gen = g.tuples(g.floats(width=p.get('width',32), allow_subnormal=p['subnormal'],
                                    **bounds), g.booleans())
            h.run(body, database=None, seed=p['seed'], test_cases=p['budget'],
                  reproduce_blob=p['blob'])
        except h.InvalidArgument as error:
            return dict(calls=calls, failures=[['InvalidArgument',str(error)]])
        except (Matched, h.DidNotReproduce) as error:
            return dict(calls=calls, failures=[[type(error).__name__]])
    raise ValueError('missing reproduction outcome')


entries = trace_entries() if '--entries' in sys.argv else None
for line in sys.stdin:
    history = json.loads(line)
    with TemporaryDirectory() as db:
        outputs = []
        visits = []
        for p in history:
            if entries is not None:
                entries.clear()
                visits.append([])
            if 'recordings' in p:
                hints = outputs[p['recordings']]['hints']
                if len(hints)!=2:
                    outputs.append(dict(unreached='missing pair of recordings'))
                    continue
                p = dict(p,blob=hints)
            if 'recording' in p:
                hints = outputs[p['recording']]['opposite' if p.get('opposite') else 'hints']
                if len(hints)!=1:
                    outputs.append(dict(unreached='missing recording'))
                    continue
                p = dict(p,blob=hints[0])
            outputs.append(float_replay(p) if p.keys() & {'ceilings','floors','specials'} else run(p,db))
            if entries is not None:
                visits[-1] = sorted(entries)
        print(json.dumps(outputs if entries is None else [outputs,visits]),flush=True)
