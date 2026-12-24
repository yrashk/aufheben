"""Move the inner mapped value across wire boundaries without changing raw slots."""
import hashlib
import json

from affine_history import run_campaign
from flag_runs import examples, probes as runs


def probes(row, bits):
    # Constrain the image at the replayed integer. Large intermediate
    # products must cancel exactly, even for a small final value.
    magnitude = 1 << bits
    for name, target, scale, selected in [
            ('below', magnitude-1, 1, 'replace'),
            ('positive', magnitude, 1, 'append'),
            ('negative', -magnitude, -1, 'append'),
            ('neighbor', -magnitude, -1, 'inside'),
            ('cancel', row['offset'], magnitude+1, 'inside')]:
        scale *= 2*abs(row['scale']) + 1
        case = dict(row, replay_seed=row['offset'], scale=scale, offset=target-scale*row['x'])
        for step, request, expected in runs(**case):
            if step == selected:
                yield name, request, expected
                break
        else:
            raise ValueError('missing flag schedule')


def campaign(seed):
    rows = examples(seed)
    histories = []
    for i, row in enumerate(rows):
        if row['x'] == 0:
            row['x'] = 1 + seed % 255
        bits = (53, 63, 64, 127, 200, 63)[i % 6]
        histories.append(list(probes(row, bits)))
        row['bits'] = bits
    return rows, histories, hashlib.sha256(json.dumps(histories, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1499001, __doc__)
