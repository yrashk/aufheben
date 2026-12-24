"""Cross rejection fifty on opposite sides of the tenth valid list."""
import hashlib
import json

from affine_history import ref, run_campaign
from list_schedule import validate
from stacked_replay import compare_rows

# Paired schedules found by scanning inner seeds against the pinned runner.
PAIRS = [(3,4,5,12,26),(3,7,6,85,1),(4,32,7,6,2),(5,129,6,91,4),(3,127,6,82,7)]


def examples(seed):
    rows = []
    def draw(tc):
        n,x,d,late,early = PAIRS[len(rows)]
        rows.append(dict(n=n,x=x,divisor=d,late=late,early=early,
                         budget=tc.draw(ref.g.integers(11,22)),
                         factor=tc.draw(ref.g.integers(2,6))))
    ref.h.run(draw,seed=seed,test_cases=len(PAIRS),database=None,phases=[ref.h.Phase.generate])
    if len(rows)!=len(PAIRS):
        raise ValueError('missing health pair')
    return rows


def probes(n,x,divisor,late,early,budget,factor):
    base = dict(kind='list',minimum=n,maximum=n,lo=-x,hi=x,multiple_of=divisor)
    traces = {}
    for step,seed,b,suppress in [('gate',late,10,False),('copies',late,budget,False),
                                  ('suppress',late,budget,True),('early',early,budget,False),
                                  ('resume',early,budget,True),('tighten',late,budget,False)]:
        p = dict(base,suppress_filter=suppress)
        if step=='tighten':
            p['multiple_of'] *= factor
        result = ref.record(p,seed,budget=b)
        trace = traces[step] = result['trace']
        blocked = step in ('early','tighten')
        status = dict(status='health_check',check='filter_too_much') if blocked else dict(status='pass')
        if result['result']!=status:
            raise ValueError((step,p,result['result']))
        validate(p,trace,b,expected_valid=len(trace)-50 if blocked else b)
        if blocked and (len(trace)>59 or trace[-1]['verdict']!='reject'):
            raise ValueError('wrong cutoff')
        yield step,dict(program=p,seed=seed,budget=b),result
    gate,long = traces['gate'],traces['copies']
    if len(gate)!=59 or gate!=long[:59] or long!=traces['suppress']:
        raise ValueError('wrong valid gate')
    if len(traces['early'])!=59 or traces['early']!=traces['resume'][:59]:
        raise ValueError('missing ninth valid case')
    for a,b in zip(traces['tighten'],gate):
        if a['choice_nodes']!=b['choice_nodes']:
            raise ValueError('predicate changed pre-gate choices')
    donor = gate[-1]['draws'][0]
    seen = [e['draws'][0] for e in gate]
    edits = []
    for event in long[59:61]:
        xs = event['draws'][0]
        changed = [i for i,(u,v) in enumerate(zip(xs,donor,strict=True)) if u!=v]
        if (event['verdict']!='reject' or xs in seen or len(changed)!=1 or
            xs[changed[0]] not in donor or changed[0] in edits):
            raise ValueError('expected two rejected copies of one donor')
        seen.append(xs)
        edits.extend(changed)


def campaign(seed):
    rows = examples(seed)
    cases = [[(s,ref.encode(q),ref.encode(r)) for s,q,r in probes(**row)] for row in rows]
    return rows,cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


def public(seed,subset=None):
    requests,expected = [],{}
    for row in examples(seed):
        for step,q,r in probes(**row):
            if subset and step!=subset:
                continue
            q = dict(q,observe_rejection=True)
            requests.append((step,q))
            expected[json.dumps(q,sort_keys=True)] = dict(calls=[e['draws'] for e in r['trace']],
                reached_assertion=[e['verdict']=='pass' for e in r['trace']],
                status=r['result'].get('check','returned'))
    if not requests:
        raise ValueError('unknown late health subset')
    return compare_rows('list-late-health-public',seed,requests,lambda q:expected[json.dumps(q,sort_keys=True)])


if __name__=='__main__':
    run_campaign(campaign,1529101,__doc__)
