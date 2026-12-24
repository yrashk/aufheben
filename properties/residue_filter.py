"""Require raw choices that fail both assumptions before projection."""
import hashlib
import json

from affine_history import run_campaign
from joint_filter import probes, programs


def campaign(seed):
    rows = programs(seed, shifted=True)
    cases = [list(probes(**row)) for row in rows]
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1503103, __doc__)
