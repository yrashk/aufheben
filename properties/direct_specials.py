"""Check independent NaN and infinity flags on the direct Python worker."""
from affine_history import run_campaign
import direct_floors
import public_history


def campaign(seed):
    return direct_floors.campaign(seed,public_history.specials)


if __name__ == '__main__':
    run_campaign(campaign,1581103,__doc__)
