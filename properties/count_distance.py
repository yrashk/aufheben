"""Match the reference writer when the last reading copies the first after thousands of bytes."""
import hashlib
import json

from count_span import replay_steps
from marker_chain import run_campaign
from pair_replay import body


def campaign(seed):
    # Keep this historical pair fixed. Each integer record has a six-byte header.
    if seed != 0:
        raise ValueError('use seed zero for the two fixed distance witnesses')
    rows = []
    for n, distance in [(700, 5579), (1024, 8171)]:
        xs = [n, 65600] + [1]*14 + [128]*(n-16) + [65600]
        if len(body(xs)) != 12 + distance + 9:
            raise ValueError('wrong distance to final reading')
        rows.append(([n, distance], replay_steps(xs)))
    return rows, hashlib.sha256(json.dumps(rows, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 0, __doc__)
