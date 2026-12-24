"""Reread the winning infinity sign before probing a finite magnitude."""
import hashlib
import json
import math
import sys

from affine_history import run_campaign
from float_infinity import MAX
from float_transfer import valid
from float_verdict import word
import oracle
import reference as ref

STEPS = ('either','negative','positive-zero','negative-zero','reverse','fold')


def verify(run, width, floor, transform, ceiling):
    either = transform == 'abs'
    entry = next(e for e in run['trace'] if e['verdict']=='fail')
    if entry['phase'] != 'generate' or entry['draws'] != [oracle.portable(-math.inf)]:
        raise ValueError('missed negative infinity')
    probes = [e for e in run['trace'] if e['phase']=='shrink']
    if ceiling is None:
        flip = probes[2]
        if flip['draws'] != [oracle.portable(math.inf)] or flip['accepted'] != either:
            raise ValueError('wrong sign transition')
    elif any(e['draws'] == [oracle.portable(math.inf)] for e in probes):
        raise ValueError('positive infinity above ceiling')
    raw = sys.float_info.max if either else -sys.float_info.max
    projected = raw if width == 64 else MAX if ceiling is None else ceiling
    trial = probes[3 if ceiling is None else 2]
    if (trial['choice_nodes'][0]['value'] != raw or trial['draws'] != [oracle.portable(projected)]
            or trial['accepted'] != (either or width == 64)):
        raise ValueError('wrong finite sign or projection',trial)
    winner = floor if either else -floor if width == 64 else -math.inf
    if run['result']['draws'] != [oracle.portable(winner)]:
        raise ValueError('wrong sign winner',run['result'])
    return len(probes)


def replay(name, run, width, value, floor, transform, fails):
    raw = run['trace'][-1]['choice_nodes'][0]['value']
    bits = raw[1] if isinstance(raw,list) else word(raw)
    _,req,expected = valid(name,[(bits,width,word(value),None)])
    if req['blob'] != run['result']['blob']:
        raise ValueError('lost winning tape')
    p = dict(req['program'],fail_transform=transform,fail_at=floor)
    calls = []
    def prop(tc):
        x = tc.draw(oracle.generator(p))
        calls.append(word(x))
        if (-x if transform == 'negate' else abs(x)) >= floor:
            raise AssertionError(x)
    try:
        ref.h.run(prop,reproduce_blob=req['blob'],database=None)
    except ref.h.DidNotReproduce:
        if fails:
            raise
    except AssertionError:
        if not fails:
            raise
    else:
        raise ValueError('missing replay verdict')
    if calls != [word(value)]*(1 if fails else 4):
        raise ValueError('unexpected sign replay',calls)
    expected['trace'][0]['verdict'] = 'fail' if fails else 'pass'
    return name,dict(req,program=p),expected


def probes(width, seed, budget, offset):
    floor = MAX - offset*2.**104
    runs, counts = {}, {}
    for name,ceiling in zip(STEPS[:4],(None,None,0.,-0.),strict=True):
        transform = 'abs' if name == 'either' else 'negate'
        p = dict(kind='float',width=width,fail_at=floor,fail_transform=transform)
        if ceiling is not None:
            p['hi'] = ceiling
        run = runs[name] = oracle.record(p,seed,budget)
        counts[name] = verify(run,width,floor,transform,ceiling)
        yield name,dict(program=p,seed=seed,budget=budget),ref.encode(run)
    if (counts['positive-zero'] != counts['negative-zero']+1 or
            len({runs[k]['result']['blob'] for k in STEPS[1:4]}) != 1):
        raise ValueError('signed ceiling schedule changed')
    yield replay('reverse',runs['either'],width,floor,floor,'negate',False)
    value = -floor if width == 64 else -math.inf
    yield replay('fold',runs['negative'],width,value,floor,'abs',True)


def campaign(seed):
    rows = []
    def draw(tc):
        rows.append(dict(width=tc.draw(ref.g.sampled_from([32,64])),
                         seed=tc.draw(ref.g.sampled_from([203,224,244,320,352,608,631,645,697,782,853])),
                         budget=tc.draw(ref.g.sampled_from([1,2,7,16,32])),
                         offset=tc.draw(ref.g.integers(0,4095))))
    ref.h.run(draw,seed=seed,test_cases=12,phases=[ref.h.Phase.generate],database=None)
    cases = [list(probes(**row)) for row in rows]
    return rows,cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign,1595101,__doc__)
