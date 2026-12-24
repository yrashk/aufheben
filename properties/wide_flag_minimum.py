"""Isolate the affine projection and window with one recorded integer."""
import hashlib
import json

from affine_history import run_campaign
from forced_product import integer, product, replay


def campaign(seed):
    rows = [dict(seed=seed, raw=1)]
    nodes = [dict(type='integer', value=1, was_forced=False,
                  constraints=dict(min_value=1, max_value=1, shrink_towards=0, weights=None))]
    steps = []
    for name, scale, offset, high in [
            ('overflow', 2**63-1, 1, 2**63),
            ('neighbor', 1, -2**53-1, -2**53-1),
            ('cancel', 2**63, -2**63, -1)]:
        p = dict(product(dict(integer(1, 1), kind='affine', scale=scale, offset=offset)),
                 fail_at=(), fail_through=(high,))
        value = scale + offset
        verdict = 'pass' if value > high else 'fail'
        steps.append((name, *replay(p, [1], nodes, (value,), verdict, seed)))
    return rows, [steps], hashlib.sha256(json.dumps([steps], sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 0, __doc__)
