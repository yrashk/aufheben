"""Cancel wide products at signed wire edges inside forced Boolean runs."""
import hashlib
import json

from affine_history import run_campaign
from flag_runs import examples, probes


def campaign(seed):
    rows = examples(seed)
    histories = []
    for i, row in enumerate(rows):
        # Exercise both signs of the product independently of the final sign.
        bits = (255, 256, 511, 1024)[i % 4]
        x = (-32768, 65535-row['width'], row['x'] or -1)[i % 3]
        scale = (1 << bits) + seed + abs(row['scale'])
        if row['flag']:
            scale = -scale
        row.update(x=x, scale=scale, replay_seed=seed, offset=-x*scale)
        history = []
        for name, value, step in [
                ('zero', 0, 'replace'), ('borrow', -1, 'inside'),
                ('plain', (1 << 63)-1, 'append'), ('tag', -(1 << 63), 'append'),
                ('cross', 1 << 63, 'inside'), ('carry', -(1 << bits), 'replace')]:
            case = dict(row, offset=row['offset']+value)
            history.append(next((name, q, expected) for k, q, expected in probes(**case) if k == step))
        histories.append(history)
    return rows, histories, hashlib.sha256(json.dumps(histories, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1500011, __doc__)
