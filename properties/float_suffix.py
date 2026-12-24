"""Distinguish a tied NaN from a shorter failure by varying the remaining draws."""
import contextlib
import hashlib
import io
import json
import math
import struct
from mixed_campaign import payload

from affine_history import run_campaign
from float_nan_tie import CANON, SIGN, pattern, window
from float_transfer import valid
from float_verdict import word
import oracle
import reference as ref

STEPS = ('fixed','shorten','retain','discover','trim','tighten','forced','exhaust')
HEX = f'{CANON:016x}'


def verify_blob(run):
    final = run['trace'][-1]
    nodes = final['choice_nodes']
    data = struct.pack('<IBQ',len(nodes),2,pattern(final))
    data += b''.join(bytes([1,n['value']]) for n in nodes[1:])
    if payload(run['result']['blob']) != data or run['result']['draws'] != final['draws']:
        raise ValueError('wrong consumed prefix')


def verify(p, run, original, shorten, retain):
    trace = run['trace']
    first = next(e for e in trace if e['verdict']=='fail')
    if first['phase'] != 'generate' or pattern(first) != original or len(first['draws']) < 2:
        raise ValueError('missing initial suffix')
    canonical = next(e for e in trace if e['phase']=='shrink' and pattern(e)==CANON)
    if (canonical['accepted'] != (shorten and not retain)
            or canonical['verdict'] != ('pass' if retain else 'fail')
            or (len(canonical['choice_nodes'])==1) != shorten):
        raise ValueError('wrong canonical decision')
    verify_blob(run)
    if sum(e['phase']=='unreported' for e in trace) != 5:
        raise ValueError('wrong number of confirmations')
    for e in trace:
        if e['phase']=='unreported':
            if e['draws'] != first['draws'] or e['choice_nodes'] is not None:
                raise ValueError('unstable confirmation')
            continue
        head = dict(phase='generate',verdict='pass',draws=e['draws'][:1],
                    choice_nodes=e['choice_nodes'][:1])
        oracle.validate_float(p,head)
        if e['verdict']=='interrupted':
            if (e['phase']!='shrink' or e['accepted'] or (pattern(e)==CANON and shorten)
                    or len(e['draws'])!=1 or len(e['choice_nodes'])!=1):
                raise ValueError('invalid interruption')
            continue
        bits = pattern(e)
        fails = (bits & (SIGN-1)) == (original & (SIGN-1)) if retain else (bits & (SIGN-1)) > 0x7ff0000000000000
        if e['verdict'] != ('fail' if fails else 'pass'):
            raise ValueError('wrong predicate')
        if (len(e['draws'])==1) != (shorten and bits==CANON):
            raise ValueError('wrong branch')
        if len(e['draws'])>1:
            nested = p['suffix'][0]['kind']=='tuple'
            count = len(p['suffix'][0]['parts']) if nested else len(p['suffix'])
            leaves = e['draws'][1] if nested else e['draws'][1:]
            nodes = [dict(type='boolean',value=x,constraints=dict(p=.5),was_forced=False)
                     for x in leaves]
            if (len(leaves)!=count or any(type(x)!=bool for x in leaves)
                    or nodes!=e['choice_nodes'][1:]):
                raise ValueError('wrong suffix nodes')
    final = trace[-1]
    if final['phase']!='final' or pattern(final) != (original if retain else CANON):
        raise ValueError('wrong final payload')
    if any(n['value'] is not False for n in final['choice_nodes'][1:]):
        raise ValueError('unreduced Boolean')
    if shorten and not retain and not any(e['verdict']=='interrupted' for e in trace):
        raise ValueError('missing exhausted probe')


def replay(name, p, blob, verdict):
    calls = []
    def prop(tc):
        draws = []
        calls.append(draws)
        x = ref.draw(tc,p,draws)
        if p['fail_at'] <= (word(x) & (SIGN-1)) <= p.get('fail_through',SIGN-1):
            raise AssertionError(x)
    with contextlib.redirect_stderr(io.StringIO()):
        try:
            ref.h.run(prop,database=None,reproduce_blob=blob)
        except ref.h.DidNotReproduce:
            if verdict=='fail':
                raise
        except AssertionError:
            if verdict!='fail':
                raise
        else:
            raise ValueError('missing replay verdict')
    forced = name=='forced'
    draws = [['f64',HEX]] + ([True] if forced else [])
    if oracle.portable(calls) != [draws]*(1 if verdict=='fail' else 4):
        raise ValueError('unexpected replay path',name,calls)
    req = dict(op='replay',program=p,blob=blob)
    if verdict=='interrupted':
        return req,None
    _,_,expected = valid(name,[(CANON,p['width'],CANON,None)],True if forced else None)
    event = expected['trace'][0]
    event.update(draws=draws,verdict=verdict)
    if forced:
        event['choice_nodes'][1].update(constraints={'p':1.},was_forced=True)
    return req,expected


def probes(width, seed, budget, count, nested, flip):
    suffix = [dict(kind='boolean') for _ in range(count)]
    if nested:
        suffix = [dict(kind='tuple',parts=suffix)]
    fixed = dict(window(width),kind='float-prefix',suffix=suffix)
    cut = dict(fixed,skip_bits=HEX)
    control = oracle.record(fixed,seed,budget)
    original = pattern(next(e for e in control['trace'] if e['verdict']=='fail'))
    strict = dict(cut,fail_at=original & (SIGN-1),fail_through=original & (SIGN-1))
    runs = {}
    for name,p in zip(STEPS[:3],(fixed,cut,strict),strict=True):
        run = runs[name] = control if name=='fixed' else oracle.record(p,seed,budget)
        verify(p,run,original,name!='fixed',name=='retain')
        yield name,dict(program=p,seed=seed,budget=budget),ref.encode(run)
    initial = dict(cut,shrink=False)
    discovery = oracle.record(initial,seed,budget)
    entry = next(e for e in control['trace'] if e['verdict']=='fail')
    if discovery['trace'][-1] != dict(entry,phase='final'):
        raise ValueError('different discovery control')
    verify_blob(discovery)
    if sum(e['phase']=='unreported' for e in discovery['trace']) != 4:
        raise ValueError('wrong discovery confirmations')
    yield 'discover',dict(program=initial,seed=seed,budget=budget),ref.encode(discovery)
    long = control['result']['blob']
    short = runs['shorten']['result']['blob']
    target = 96-width if flip else width
    req,expected = replay('trim',dict(cut,width=target),long,'fail')
    if expected['result']['blob'] != short:
        raise ValueError('wrong shortened tape')
    yield 'trim',req,expected
    yield 'tighten',*replay('tighten',dict(strict,width=target),short,'pass')
    def restore(probability):
        return dict(fixed,width=target,suffix=[dict(kind='weighted',p=probability)])
    forced = replay('forced',restore(1.),short,'fail')
    yield 'forced',*forced
    stale,_ = replay('exhaust',restore(math.nextafter(1.,0.)),short,'interrupted')
    yield 'exhaust',stale,dict(control=forced,retry=True)


def campaign(seed):
    rows = []
    def draw(tc):
        rows.append(dict(width=tc.draw(ref.g.sampled_from([32,64])),
                         seed=tc.draw(ref.g.sampled_from([84,108,287,324,368,451,636,913])),
                         budget=tc.draw(ref.g.sampled_from([1,2,7,16,32])),
                         count=tc.draw(ref.g.integers(1,3)),
                         nested=tc.draw(ref.g.booleans()),flip=tc.draw(ref.g.booleans())))
    ref.h.run(draw,seed=seed,test_cases=12,phases=[ref.h.Phase.generate],database=None)
    cases = [list(probes(**row)) for row in rows]
    return rows,cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign,1596101,__doc__)
