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


def run(p, db):
    calls, events, hints, failures = [], [], [], []

    def prop(tc):
        if 'trigger' in p:
            return choice(tc,p,calls)
        if 'items' in p:
            calls.append(machine(tc,p))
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
        if isinstance(o,h.TestCaseObservation):
            if 'items' in p or 'trigger' in p:
                events.append([o.metadata.phase,o.status,o.metadata.choice_nodes])
            else:
                events.append([o.metadata.phase,o.status,o.arguments,o.metadata.choice_nodes])
                if 'score' in p or 'precision' in p:
                    events[-1].append(o.features)

    def hint(blob):
        hints.append(blob)
        return 'saved '+blob

    try:
        with h.observe(observe):
            h.run(prop,seed=p['seed'],test_cases=p['budget'],
                  database=db if 'key' in p else '',database_key=p.get('key'),
                  phases=[h.Phase[x] for x in p['phases']],observability_phases=[h.Phase[x] for x in p.get('visible',h.Phase.__members__)],
                  explicit_cases=[ExplicitCase((p['explicit'],),{})] if 'explicit' in p else (),
                  report_multiple_failures=p.get('multiple',False),
                  stop_on_first_failure=p.get('stop',True),verbosity=h.Verbosity.quiet,
                  reproducer=hint,reproduce_blob=p.get('blob'))
    except Exception as e:
        for exc in getattr(e,'exceptions',[e]):
            args = [] if isinstance(exc,h.DidNotReproduce) else [str(x) for x in exc.args]
            failures.append([type(exc).__name__,args])
    return dict(calls=calls,events=events,hints=hints,failures=failures)


for line in sys.stdin:
    history = json.loads(line)
    with TemporaryDirectory() as db:
        outputs = []
        for p in history:
            if 'recording' in p:
                hints = outputs[p['recording']]['hints']
                if len(hints)!=1:
                    outputs.append(dict(unreached='missing recording'))
                    continue
                p = dict(p,blob=hints[0])
            outputs.append(run(p,db))
        print(json.dumps(outputs),flush=True)
