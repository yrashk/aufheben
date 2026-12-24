"""Read mixed signed and unsigned choices, then save the consumed dependent triple."""
import hashlib
import json

from affine_history import ref, run_campaign
from list_prefix import canonical
from oracle import validate_dependent
from wide_replay import envelope, tape


def examples(seed):
    if not seed:
        return [dict(a=-2**63,b=2**63,inner=0,width=8,extra=1,tail=[],compressed=False)]
    rows = []

    def draw(tc):
        width, small = [(8,1),(16,2),(8,4),(16,1),(16,4),(8,2)][len(rows)]
        limit = 1 << (width*8-1)
        a = -limit + tc.draw(ref.g.integers(0,255))
        b = limit + tc.draw(ref.g.integers(0,255))
        inner = tc.draw(ref.g.integers(-(1 << (8*small-1)),(1 << (8*small-1))-1))
        extra = tc.draw(ref.g.integers(1,6))
        tail = tc.draw(ref.g.lists(ref.g.integers(-256,256),min_size=1,max_size=3))
        rows.append(dict(a=a,b=b,inner=inner,width=width,small=small,extra=extra,tail=tail,
                         compressed=tc.draw(ref.g.booleans())))

    ref.h.run(draw,seed=seed,test_cases=6,database=None,phases=[ref.h.Phase.generate])
    if len(rows)!=6:
        raise ValueError('missing mixed-width histories')
    return rows


def fixed(x,width,unsigned):
    tag = width.bit_length()-1 + 5*unsigned
    return bytes([0,tag])+x.to_bytes(width,'little',signed=not unsigned)


def history(a,b,inner,width,extra,tail,compressed,small=1):
    if not a < inner < b or b < 2**(width*8-1):
        raise ValueError('missing unsigned high bit or strict interior')
    lo,hi = a-extra,b+extra
    for step in ('canonical','legacy','extended','reverse','high','repair','low'):
        x = b if step in ('high','repair') else a if step=='low' else inner
        xs = (b,a,x) if step=='reverse' else (a,b,x)
        point = x+int(step=='repair')
        p = dict(kind='dependent',lo=lo,hi=hi,fail_at=point,fail_through=point)
        blob = canonical(xs)
        if step=='canonical':
            source = blob
        else:
            parts = [fixed(v,width if v in (a,b) else small,v==b) for v in xs]
            if step=='extended':
                parts = [tape(v,extra)[4:] for v in xs]
            parts.extend(tape(v)[4:] for v in tail)
            source = envelope(len(parts).to_bytes(4,'little')+b''.join(parts),compressed)
            if source==blob:
                raise ValueError('unchanged alternate tape')
        nodes = [dict(type='integer',value=v,was_forced=False,
                      constraints=dict(min_value=l,max_value=h,shrink_towards=0,weights=None))
                 for v,(l,h) in zip(xs,[(lo,hi),(lo,hi),(a,b)],strict=True)]
        event = dict(phase='final',verdict='pass' if step=='repair' else 'fail',
                     draws=list(xs),choice_nodes=ref.encode(nodes))
        validate_dependent(p,event)
        yield step,dict(program=p,op='replay',blob=source),dict(trace=[event],result=dict(blob=blob))


def campaign(seed):
    rows = examples(seed)
    cases = [[(s,ref.encode(q),ref.encode(r)) for s,q,r in history(**row)] for row in rows]
    return rows,cases,hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign,1517101,__doc__)
