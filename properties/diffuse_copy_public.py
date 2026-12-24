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


def public_values(x):
    # Public Python API calls use integers, including inside tuple bounds.
    if isinstance(x, dict):
        return {k: public_values(v) for k, v in x.items()}
    if isinstance(x, list):
        if len(x) == 2 and x[0] == 'integer':
            n = int(x[1])
            if abs(n) < 2**63 or str(n) != x[1]:
                raise ValueError('invalid integer tag')
            return n
        return list(map(public_values, x))
    return x


def compare_products(generate, law, seed, subset=None):
    _, cases, _ = generate(seed)
    rows, predictions = [], {}
    for history in cases:
        for name, request, result in history:
            if subset not in (None, name):
                continue
            request = public_values(request)
            calls = [public_values(event['draws']) for event in result['trace']]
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
    group.add_argument('--projection-edges', action='store_true')
    group.add_argument('--projection-release', action='store_true')
    group.add_argument('--shifted-tail', action='store_true')
    group.add_argument('--wide-flags', action='store_true')
    group.add_argument('--giant-copy', action='store_true')
    group.add_argument('--inner-prefix', action='store_true')
    group.add_argument('--flag-release', action='store_true')
    group.add_argument('--typed-slot', action='store_true')
    group.add_argument('--width-switch', action='store_true')
    args = parser.parse_args()
    if args.width_switch:
        from width_switch import campaign as switch
        data = compare_products(switch, 'width-switch-public', args.seed, args.subset)
    elif args.typed_slot:
        from typed_slot import campaign as typed
        data = compare_products(typed, 'typed-slot-public', args.seed, args.subset)
    elif args.flag_release:
        from flag_release import campaign as toggled
        data = compare_products(toggled, 'flag-release-public', args.seed, args.subset)
    elif args.inner_prefix:
        from inner_prefix import campaign as inner
        data = compare_products(inner, 'inner-prefix-public', args.seed, args.subset)
    elif args.giant_copy:
        from giant_copy import campaign as transferred
        data = compare_products(transferred, 'giant-copy-public', args.seed, args.subset)
    elif args.shifted_tail:
        from shifted_tail import campaign as tail
        data = compare_products(tail, "shifted-tail-public", args.seed, args.subset)
    elif args.projection_release:
        from projection_generation import campaign as release
        data = compare_products(release, "projection-release-public", args.seed, args.subset)
    elif args.projection_edges:
        from projection_edges import campaign as edges
        data = compare_products(edges, 'projection-edges-public', args.seed, args.subset)
    elif args.wide_flags:
        from wide_flag_runs import campaign as wide
        data = compare_products(wide, 'wide-flag-runs-public', args.seed, args.subset)
    elif args.flag_runs:
        from flag_runs import campaign as flags
        data = compare_products(flags, 'flag-runs-public', args.seed, args.subset)
    else:
        data = run(args.seed, args.subset, forced=args.forced)
    print(json.dumps(data, indent=2))
