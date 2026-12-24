"""Replay actual failure blobs, then move the threshold one binary64 step above the callback."""
import hashlib
import json
import math
import struct

from affine_history import run_campaign
from float_verdict import replay
from float_windows import draw
import oracle
import reference as ref


def campaign(seed):
    rows, cases = [], []
    ref.h.run(lambda tc: rows.append(draw(tc)), seed=seed, test_cases=128,
              phases=[ref.h.Phase.generate], database=None)
    for row in rows:
        p = row['program']
        run = oracle.record(p,row['seed'],row['budget'])
        row['improved'] = any(e.get('accepted') for e in run['trace'])
        row['status'] = run['result']['status']
        if row['status'] == 'pass':
            continue
        blob = run['result']['blob']
        event = run['trace'][-1]
        projected = int(event['draws'][0][1],16)
        x, = struct.unpack('>d',projected.to_bytes(8,'big'))
        req = dict(op='replay',program=p,blob=blob)
        history = []
        for name, floor, ceiling, fails in [
                ('winner',p['fail_at'],p['fail_through'],True),
                ('successor',math.nextafter(x,math.inf),None,False)]:
            expected = ref.encode(dict(trace=[dict(event)],result=dict(blob=blob)))
            history.append(replay(name,req,expected,projected,floor,ceiling,fails))
        cases.append(history)
    return rows, cases, hashlib.sha256(json.dumps(cases,sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign,1588691,__doc__)
