"""Check Python public callbacks across the ten-case copy boundary."""
import argparse
import json

from diffuse_copy import campaign
from stacked_replay import compare_rows


def run(seed, subset=None, *, forced=False):
    if forced:
        from forced_product import campaign as generate
    else:
        generate = campaign
    law = 'forced-product-public' if forced else 'diffuse-copy-public'
    return compare_products(generate, law, seed, subset)


def compare_products(generate, law, seed, subset=None):
    _, cases, _ = generate(seed)
    rows, predictions = [], {}
    for history in cases:
        for name, request, result in history:
            if subset not in (None, name):
                continue
            calls = [event['draws'] for event in result['trace']]
            rows.append((name, request))
            expected = dict(calls=calls, status='returned')
            if request.get('op') == 'replay':
                expected = (dict(calls=calls, status=calls[0]) if result['trace'][0]['verdict'] == 'fail'
                            else dict(calls=calls*4, status='miss'))
            predictions[json.dumps(request, sort_keys=True)] = expected
    if not rows:
        raise ValueError('unknown subset')
    return compare_rows(law, seed, rows,
                        lambda p: predictions[json.dumps(p, sort_keys=True)])


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--seed', type=int, default=1496001)
    parser.add_argument('--subset')
    group = parser.add_mutually_exclusive_group()
    group.add_argument('--forced', action='store_true')
    group.add_argument('--flag-runs', action='store_true')
    args = parser.parse_args()
    if args.flag_runs:
        from flag_runs import campaign as flags
        data = compare_products(flags, 'flag-runs-public', args.seed, args.subset)
    else:
        data = run(args.seed, args.subset, forced=args.forced)
    print(json.dumps(data, indent=2))
