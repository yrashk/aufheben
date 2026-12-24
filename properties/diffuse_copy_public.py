"""Check Python public callbacks across the ten-case copy boundary."""
import argparse
import json

from diffuse_copy import campaign
from stacked_replay import compare_rows


def run(seed, subset=None):
    _, cases, _ = campaign(seed)
    rows, predictions = [], {}
    for history in cases:
        for name, request, result in history:
            if subset not in (None, name):
                continue
            calls = [event['draws'] for event in result['trace']]
            rows.append((name, request))
            predictions[json.dumps(request, sort_keys=True)] = dict(calls=calls, status='returned')
    if not rows:
        raise ValueError('unknown subset')
    return compare_rows('diffuse-copy-public', seed, rows,
                        lambda p: predictions[json.dumps(p, sort_keys=True)])


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--seed', type=int, default=1496001)
    parser.add_argument('--subset')
    args = parser.parse_args()
    print(json.dumps(run(args.seed, args.subset), indent=2))
