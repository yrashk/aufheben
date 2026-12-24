"""Cross the largest binary32 draw while shrinking positive infinity at both widths."""
import hashlib
import json
import math
import sys

from affine_history import run_campaign
from float_transfer import INF, float_node
from float_verdict import check, word
import oracle
import reference as ref

MAX = float.fromhex('0x1.fffffep127')
RAW = 0x480ffffffbfffffc
STEPS = ('narrow','wide','above-narrow','above-wide','exclude','widen','cap')


def verify(run, width, threshold):
    trace = run['trace']
    attempts = [e for e in trace if e['phase']=='shrink']
    blocked = width == 32 and threshold > MAX
    entry = next(e for e in trace if e['verdict']=='fail')
    if entry['phase'] != 'generate' or entry['choice_nodes'] != [ref.encode(float_node(INF,width))]:
        raise ValueError('missed infinity entry')
    for event, raw in zip(attempts[:3], (0.,1.,sys.float_info.max),strict=True):
        draw = min(raw,MAX) if width == 32 else raw
        if (event['choice_nodes'] != [ref.encode(float_node(word(raw),width))] or
                event['draws'] != [oracle.portable(draw)] or
                event['accepted'] != (draw >= threshold) or
                event['verdict'] != ('fail' if draw >= threshold else 'pass')):
            raise ValueError('wrong finite probe',event)
    if blocked and any(e['accepted'] for e in attempts):
        raise ValueError('accepted a finite binary32 candidate above maximum')
    winner = math.inf if blocked else threshold
    raw = RAW if width == 32 and not blocked else word(winner)
    if (run['result']['draws'] != [oracle.portable(winner)] or
            trace[-1]['choice_nodes'] != [ref.encode(float_node(raw,width))]):
        raise ValueError('wrong raw winner',run['result'])


def probes(seed, budget, offset):
    above = MAX + offset * math.ulp(MAX)
    for name,width,floor in zip(STEPS[:4],(32,64,32,64),(MAX,MAX,above,above),strict=True):
        p = dict(kind='float',width=width,fail_at=floor)
        run = ref.encode(oracle.record(p,seed,budget))
        verify(run,width,floor)
        if name == 'narrow':
            blob = run['result']['blob']
        yield name,dict(program=p,seed=seed,budget=budget),run
    for name,width,top,fails in [('exclude',32,None,False),('widen',64,None,True),('cap',64,above,False)]:
        field = (RAW,width,RAW if width == 64 else word(MAX),None)
        step = check(name,field,above,top,fails)
        if step[1]['blob'] != blob:
            raise ValueError('lost raw binary32 winner')
        yield step


def campaign(seed):
    rows = []
    def draw(tc):
        rows.append(dict(seed=tc.draw(ref.g.sampled_from([25,29,45,86,161,274,414,489])),
                         budget=tc.draw(ref.g.sampled_from([1,2,7,16,32])),
                         offset=tc.draw(ref.g.integers(1,2**28))))
    ref.h.run(draw,seed=seed,test_cases=12,phases=[ref.h.Phase.generate],database=None)
    cases = [list(probes(**row)) for row in rows]
    return rows,cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign,1594601,__doc__)
