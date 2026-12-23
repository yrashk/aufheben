"""Translate a filtered failure search between 17-byte and 24-byte choices."""
import hashlib
import json

from affine_history import ref, run_campaign
from anchored_history import examples, probes, program
from list_prefix import canonical


def placements(row):
    for side, sign in [('lower', 1), ('upper', -1)]:
        for bits in (128, 190):
            origin = row['origin'] + 2**bits
            yield f'{side}_{bits}', program(**dict(row, origin=origin), sign=sign)


def campaign(seed):
    rows = examples(seed, placements)
    cases = []
    for row in rows:
        history = []
        for step, req, result in probes(**row, layout=placements):
            p = req['program']
            minimum = -(-row['threshold']//row['divisor'])*row['divisor']
            raw = p['scale'] * (minimum-p['offset'])
            if result['result']['blob'] != canonical((raw,)):
                raise ValueError('expected the raw choice, not the projected distance')
            history.append((step, ref.encode(req), ref.encode(result)))
        cases.append(history)
    return rows, cases, hashlib.sha256(json.dumps(cases, sort_keys=True).encode()).hexdigest()


if __name__ == '__main__':
    run_campaign(campaign, 1481301, __doc__)
