"""Replay a closer failure when a signed singleton search stops short."""
import hashlib
import json

from affine_history import ref, run_campaign
from singleton_history import endpoint, examples, probes, scalar


def campaign(seed):
    rows, cases = [], []
    for row in examples(seed, explore=True):
        p = scalar(row['lo'], row['hi'], row['cut'], row['divisor'])
        run = ref.record(p, row['seed'], budget=row['budget'])
        if run['result']['draws'] == [endpoint(row['cut'],row['divisor'])]:
            continue
        rows.append(row)
        cases.append(list(probes(**row, stalled=True)))
    if not rows:
        raise ValueError('no stalled searches')
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1489001, __doc__)
