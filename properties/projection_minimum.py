"""One raw slot at a time isolates coefficient limits and carry direction."""
import hashlib
import json

from affine_history import run_campaign
from forced_product import integer, product, replay


def campaign(seed):
    rows = [dict(raw=1)]
    nodes = [dict(type='integer', value=1, was_forced=False,
                  constraints=dict(min_value=1, max_value=1, shrink_towards=0, weights=None))]
    steps = []
    for name, scale, target in [
            ('decimal', 10**17, 0), ('binary', 2**191, 0),
            ('negative', 10**511, -1), ('positive', -10**511, 1)]:
        leaf = dict(integer(1, 1), kind='affine', scale=scale, offset=target-scale)
        p = dict(product(leaf), fail_at=(target,), fail_through=(target,))
        steps.append((name, *replay(p, [1], nodes, (target,), 'fail', seed)))
    return rows, [steps], hashlib.sha256(json.dumps([steps], sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 0, __doc__)
