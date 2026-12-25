"""Replay rounding ties through integer and floating zero slots in a tuple."""
import hashlib
import json
import struct
import zlib

from affine_history import run_campaign
from float_product import verify
from float_transfer import SIGN, float_node
from float_verdict import word
import oracle
import reference as ref
from wide_replay import envelope, tape

STEPS = 'tie flip widen prefix swap'.split()


def probes(exponent, tail, depth, compressed, radius):
    edge = 2.**exponent
    mid = word(edge + 2.**(exponent-24))
    body = struct.pack('<IBQ',4,2,mid) + tape(0)[4:] + struct.pack('<BQBB',2,SIGN,1,tail)
    blob = envelope(body,compressed)
    canonical = envelope(body,len(zlib.compress(body)) < len(body))
    for step in STEPS:
        width = 64 if step=='widen' else 32
        parts = [dict(kind='float',width=width),dict(kind='integer',lo=-radius,hi=radius),
                 dict(kind='float',width=32),dict(kind='boolean')]
        if step=='swap':
            parts[1],parts[2] = parts[2],parts[1]
        gen = ref.g.tuples(*(oracle.generator(p) if p['kind']=='float' else ref.compile_generator(p)
                             for p in parts))
        p = dict(kind='tuple',parts=parts)
        low = (edge,0,0.)
        high = low if step=='prefix' else low + (not tail if step=='flip' else tail,)
        if step=='flip':
            low = high
        # Powers of two have an even significand, so a halfway value rounds down.
        projected = word(edge) if width==32 else mid
        values = [['f64',f'{projected:016x}'],0,['f64',f'{SIGN:016x}'],tail]
        for _ in range(depth):
            gen = ref.g.tuples(gen)
            p = dict(kind='tuple',parts=[p])
            low,high,values = (low,),(high,),[values]
        req = ref.encode(dict(op='replay',program=dict(p,fail_at=low,fail_through=high),blob=blob))
        if step=='swap':
            verify(step,blob,gen,low,high,False,dict(draws=[]))
            yield step,req,dict(control=control,retry=True)
            continue
        nodes = [float_node(mid,width),
                 dict(type='integer',value=0,was_forced=False,
                      constraints=dict(min_value=-radius,max_value=radius,weights=None,shrink_towards=0)),
                 float_node(SIGN,32),
                 dict(type='boolean',value=tail,was_forced=False,constraints=dict(p=0.5))]
        fails = step=='tie'
        event = dict(draws=[values],phase='final',choice_nodes=nodes,verdict='fail' if fails else 'pass')
        verify(step,blob,gen,low,high,fails,event)
        expected = ref.encode(dict(trace=[event],result=dict(blob=canonical)))
        if step=='tie':
            control = req,expected
        yield step,req,expected


def campaign(seed):
    rows = []
    def draw(tc):
        rows.append(dict(exponent=tc.draw(ref.g.integers(-20,24)),tail=tc.draw(ref.g.booleans()),
                         depth=tc.draw(ref.g.integers(0,2)),compressed=tc.draw(ref.g.booleans()),
                         radius=tc.draw(ref.g.integers(1,100))))
    ref.h.run(draw,seed=seed,test_cases=12,phases=[ref.h.Phase.generate],database=None)
    if len(rows)!=12:
        raise ValueError('incomplete tuple tie campaign')
    cases = [list(probes(**row)) for row in rows]
    return rows,cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


if __name__=='__main__':
    run_campaign(campaign,1606101,__doc__)
