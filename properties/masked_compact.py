"""Test low-bit masks at distant origins within a 65,542-value interval."""
from affine_history import run_campaign
from masked_distance import campaign as masked


def campaign(seed):
    return masked(seed, compact=True)


if __name__ == '__main__':
    run_campaign(campaign, 1505101, __doc__)
