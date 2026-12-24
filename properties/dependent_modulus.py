"""Change a large odd divisor without changing the recorded dependent triple."""
import dependent_gate as gates
from affine_history import ref, run_campaign


def examples(seed):
    if not seed:
        d = 2**1087+1
        return [dict(odd=-d,divisor=d,reverse=True,padding=0,tail=[])]
    rows = []

    def draw(tc):
        width = (63,64,127,191,1086,1087,1535,2047)[len(rows)]
        d = 2**width + 2*tc.draw(ref.g.integers(0,511)) + 1
        sign = (-1 if len(rows)%2 else 1) * (-1 if seed%4==1 else 1)
        multiplier = sign*(2*tc.draw(ref.g.integers(1,63))+1)
        rows.append(dict(odd=d*multiplier,divisor=d,reverse=tc.draw(ref.g.booleans()),
                         padding=tc.draw(ref.g.integers(0,255)),
                         tail=tc.draw(ref.g.lists(ref.g.integers(-256,256),min_size=1,max_size=4))))

    ref.h.run(draw,seed=seed,test_cases=8,database=None,phases=[ref.h.Phase.generate])
    if len(rows)!=8:
        raise ValueError('missing divisor width')
    return rows


def campaign(seed):
    return gates.campaign(seed,profile=examples)


def public(seed,subset=None):
    return gates.public(seed,subset,profile=examples)


if __name__ == '__main__':
    run_campaign(campaign,1523101,__doc__)
