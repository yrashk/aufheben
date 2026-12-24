"""Check equal-ranked NaN replacements, payload-sensitive rejection and cross-width replay."""
import hashlib
import json

from affine_history import run_campaign
from float_transfer import INF, QUIET, SIGN, valid
from float_verdict import word
import oracle
import reference as ref

CANON = INF | QUIET
STEPS = ('any','payload','tighten','relax','minus','canonical')


def pattern(event):
    return int(event['draws'][0][1],16)


def verify(run, width, exact, original=None):
    trace = run['trace']
    first = next(e for e in trace if e['verdict']=='fail')
    start = pattern(first)
    if first['phase'] != 'generate' or (start & (SIGN-1)) <= INF:
        raise ValueError('missed NaN entry')
    if original is not None and start != original:
        raise ValueError('generation changed under predicate edit')
    attempts = [e for e in trace if e['phase']=='shrink']
    if any(e['accepted'] for e in attempts):
        raise ValueError('NaN tie counted as an improvement')
    if [pattern(e) for e in attempts[:4]] != [0,word(1.),word(oracle_float_max(width)),INF]:
        raise ValueError('missing ordered attempts')
    canonical = [e for e in attempts if pattern(e)==CANON]
    if start == CANON:
        if canonical:
            raise ValueError('retried canonical input')
    elif (canonical != [attempts[4]] or
          canonical[0]['verdict'] != ('pass' if exact else 'fail')):
        raise ValueError('wrong canonical probe')
    if pattern(trace[-1]) != (start if exact else CANON):
        raise ValueError('wrong tied winner')
    return start


def oracle_float_max(width):
    return float.fromhex('0x1.fffffep127' if width==32 else '0x1.fffffffffffffp1023')


def replay(name, run, width, bits, original, exact):
    _,req,expected = valid(name,[(bits,width,bits,None)])
    if req['blob'] != run['result']['blob']:
        raise ValueError('tied tape lost its payload')
    p = window(width,original if exact else None)
    calls = []
    def prop(tc):
        x = tc.draw(oracle.generator(p))
        calls.append(word(x))
        if ((word(x) & (SIGN-1)) == (original & (SIGN-1)) if exact else x != x):
            raise AssertionError(x)
    try:
        ref.h.run(prop,reproduce_blob=req['blob'],database=None)
    except ref.h.DidNotReproduce:
        if not exact:
            raise
    except AssertionError:
        if exact:
            raise
    else:
        raise ValueError('missing NaN verdict')
    if calls != [bits]*(4 if exact else 1):
        raise ValueError('wrong replay sign, payload or count',calls)
    expected['trace'][0]['verdict'] = 'pass' if exact else 'fail'
    return name,dict(req,program=p),expected


def window(width, original=None):
    p = dict(kind='float',width=width,fail_transform='magnitude_bits',fail_at=INF+1)
    if original is not None:
        p['fail_at'] = p['fail_through'] = original & (SIGN-1)
    return p


def probes(width, seed, budget, flip):
    def search(name, inner, original=None):
        p = window(width,original)
        run = oracle.record(p,inner,budget)
        start = verify(run,width,original is not None,original)
        return (name,dict(program=p,seed=inner,budget=budget),ref.encode(run)),start

    loose,start = search('any',seed)
    if (start & (SIGN-1)) == CANON:
        raise ValueError('need a distinct payload')
    yield loose
    strict,_ = search('payload',seed,start)
    yield strict
    target = 96-width if flip else width
    yield replay('tighten',loose[2],target,CANON,start,True)
    yield replay('relax',strict[2],target,start,start,False)
    for name,inner,bits in [('minus',195,SIGN|CANON),('canonical',373,CANON)]:
        step,initial = search(name,inner)
        if initial != bits:
            raise ValueError('missed canonical sign control')
        yield step


def campaign(seed):
    rows = []
    def draw(tc):
        rows.append(dict(width=tc.draw(ref.g.sampled_from([32,64])),
                         seed=tc.draw(ref.g.sampled_from([84,108,287,324,368,451,636,913])),
                         budget=tc.draw(ref.g.sampled_from([1,2,7,16,32])),
                         flip=tc.draw(ref.g.booleans())))
    ref.h.run(draw,seed=seed,test_cases=12,phases=[ref.h.Phase.generate],database=None)
    cases = [list(probes(**row)) for row in rows]
    return rows,cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign,1595601,__doc__)
