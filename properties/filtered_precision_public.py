"""Compare callbacks and exception arguments from identical public Python calls."""
import argparse
import json

from filtered_precision_history import campaign
from stacked_replay import compare_rows


def run(seed, subset=None, *, diffuse=False):
    if diffuse:
        from diffuse_history import campaign as generate
    else:
        generate = campaign
    _, cases, _ = generate(seed)
    rows, predictions = [], {}
    for history in cases:
        for name, request, result in history:
            if subset not in (None, name):
                continue
            calls = [event['draws'] for event in result['trace']]
            expected = dict(calls=calls, status=calls[-1])
            if name == 'absent' or name.endswith('_short'):
                expected = dict(calls=calls, status='returned')
            elif name.endswith(('_repair', '_reject')):
                expected = dict(calls=calls*4, status='miss')
            rows.append((name, request))
            predictions[json.dumps(request, sort_keys=True)] = expected
    if not rows:
        raise ValueError('unknown subset')
    return compare_rows('diffuse-public' if diffuse else 'filtered-precision-public', seed, rows,
                        lambda p: predictions[json.dumps(p, sort_keys=True)])


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--seed', type=int, default=1494001)
    parser.add_argument('--subset')
    parser.add_argument('--diffuse', action='store_true')
    args = parser.parse_args()
    print(json.dumps(run(args.seed, args.subset, diffuse=args.diffuse), indent=2))
