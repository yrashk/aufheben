"""Cross a signed integer limit with both parent bounds and stale child choices."""
from affine_history import run_campaign
from dependent_decimal import campaign as intervals


def campaign(seed):
    return intervals(seed,binary=True)


if __name__ == '__main__':
    run_campaign(campaign,1521101,__doc__)
