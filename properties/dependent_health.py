"""Spend the invalid budget on the third draw, then try copying accepted triples."""
import hashlib
import json

from affine_history import ref, run_campaign
from oracle import validate_dependent


def validate(program, budget, run):
    valid = invalid = 0
    result = None
    for event in run['trace']:
        if result is not None or event['phase'] != 'generate':
            raise ValueError('callback outside generation budget')
        validate_dependent(program, event)
        reject = event['draws'][2] % program['multiple_of'] != 0
        if event['verdict'] != ('reject' if reject else 'pass'):
            raise ValueError('wrong derived verdict')
        invalid += reject
        valid += not reject
        if valid == budget:
            result = dict(status='pass')
        elif invalid == 50 and valid < 10 and not program['suppress_filter']:
            result = dict(status='health_check', check='filter_too_much')
        elif invalid > 458 + 100*valid:
            result = dict(status='pass' if valid else 'unsatisfiable')
    if result is None or result != run['result']:
        raise ValueError('wrong termination')
    return valid, invalid


def examples(seed):
    if not seed:
        return [dict(seed=0,lo=1,hi=2,divisor=3,budget=11,mode='none'),
                dict(seed=0,lo=1,hi=10000,divisor=10000,budget=11,mode='partial')]
    rows = []

    def draw(tc):
        i = len(rows)
        anchor = (0,-2**53,2**63)[i//2]
        width = tc.draw(ref.g.sampled_from([127,255,256,257,1024]))
        lo = anchor - tc.draw(ref.g.integers(1,width-1))
        inner = seed ^ tc.draw(ref.g.integers(0,2**32-1))
        divisor = tc.draw(ref.g.integers(4,13))
        budget = tc.draw(ref.g.integers(13,19))
        p = dict(kind='dependent', lo=lo, hi=lo+width, multiple_of=divisor, suppress_filter=True)
        trace = ref.record(p,inner,budget=budget)['trace']
        passes = [j for j,e in enumerate(trace) if e['verdict']=='pass']
        tc.assume(len(passes)==budget)
        tenth = passes[9]
        early = i%2 == 0
        tc.assume((tenth >= 59) == early and len(trace)-budget >= 50)
        tc.assume(any(e['verdict']=='reject' for e in trace[tenth+1:]))
        tc.assume(any((a % divisor == 0) != (x % divisor == 0)
                      for a,b,x in (e['draws'] for e in trace[:10])))
        tc.assume(any(a != b and x != y and u == v == y and y in (a,b)
                      for j in passes[9:-1]
                      for a,b,x in [trace[j]['draws']] for u,v,y in [trace[j+1]['draws']]))
        rows.append(dict(seed=inner,lo=lo,hi=lo+width,divisor=divisor,budget=budget,
                         mode='early' if early else 'late'))

    ref.h.run(draw, seed=seed, test_cases=6, database=None, phases=[ref.h.Phase.generate],
              suppress_health_check=[ref.h.HealthCheck.filter_too_much])
    if len(rows) != 6:
        raise ValueError('missing health transition')
    return rows


def history(seed,lo,hi,divisor,budget,mode):
    p = dict(kind='dependent',lo=lo,hi=hi,multiple_of=divisor)
    schedules = [('suppressed',budget,True),('checked',budget,False)]
    if mode in ('early','late'):
        schedules += [('nine',9,True),('ten',10,True)]
    for name,n,suppress in schedules:
        program = dict(p,suppress_filter=suppress)
        run = ref.record(program,seed,budget=n)
        valid,invalid = validate(program,n,run)
        if name == 'suppressed':
            longest = run['trace']
            if mode in ('none','partial') and (valid,invalid) != ((0,459) if mode=='none' else (1,559)):
                raise ValueError('did not exhaust the invalid budget')
        elif run['trace'] != longest[:len(run['trace'])]:
            raise ValueError('changed callback prefix')
        if name == 'checked' and (run['result']['status']=='health_check') != (mode!='late'):
            raise ValueError('wrong health transition')
        yield name,dict(program=program,seed=seed,budget=n),run


def campaign(seed, *, wire=True):
    rows = examples(seed)
    histories = [list(history(**r)) for r in rows]
    if wire:
        histories = [[(name,ref.encode(q),ref.encode(r)) for name,q,r in h] for h in histories]
    return rows,histories,hashlib.sha256(json.dumps(histories,sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign,1514101,__doc__)
