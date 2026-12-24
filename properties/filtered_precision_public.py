"""Compare callbacks and exception arguments from identical public Python calls."""
import argparse
import json

from filtered_precision_history import campaign
from stacked_replay import compare_rows


def run(seed, subset=None, *, diffuse=False, shifted=False, cutoff=False, distant=False, joint=False, residue=False, wide=False, cancel=False, boundary=False, health=False, release=False, edge=False):
    if edge:
        from divisor_edge import campaign as generate
        from diffuse_copy_public import public_values
    elif release:
        from projected_release import campaign as generate
        from diffuse_copy_public import public_values
    elif health:
        from projected_health import campaign as generate
        from diffuse_copy_public import public_values
    elif boundary:
        from cancel_boundary import campaign as generate
        from diffuse_copy_public import public_values
    elif cancel:
        from cancel_filter import campaign as generate
        from diffuse_copy_public import public_values
    elif wide:
        from residue_wide import campaign as generate
        from diffuse_copy_public import public_values
    elif residue:
        from residue_filter import campaign as generate
    elif joint:
        from joint_filter import campaign as generate
    elif distant:
        from cdf_distant import campaign as generate
    elif cutoff:
        from cdf_window import histories as generate
    elif shifted:
        from shifted_filter import campaign as generate
        from diffuse_copy_public import public_values
    elif diffuse:
        from diffuse_history import campaign as generate
    else:
        generate = campaign
    _, cases, _ = generate(seed)
    rows, predictions = [], {}
    for history in cases:
        for name, request, result in history:
            if subset not in (None, name):
                continue
            if shifted or wide or cancel or boundary or health or release or edge:
                request, result = public_values(request), public_values(result)
            calls = [event['draws'] for event in result['trace']]
            expected = dict(calls=calls, status=calls[-1])
            if (health or release or edge) and name.endswith('_strict'):
                expected = dict(calls=calls, status='filter_too_much')
            elif (health or release) and name.endswith('_empty'):
                expected = dict(calls=calls, status='unsatisfiable')
            elif release or name in ('absent', 'generate') or name.endswith('_short') or ((cutoff or distant) and result['result'].get('status') == 'pass'):
                expected = dict(calls=calls, status='returned')
            elif name.endswith(('_repair', '_reject')) or name == 'repair':
                expected = dict(calls=calls*4, status='miss')
            rows.append((name, request))
            predictions[json.dumps(request, sort_keys=True)] = expected
    if not rows:
        raise ValueError('unknown subset')
    law = 'diffuse-public' if diffuse else 'filtered-precision-public'
    if edge:
        law = 'divisor-edge-public'
    elif release:
        law = 'projected-release-public'
    elif health:
        law = 'projected-health-public'
    elif boundary:
        law = "cancel-boundary-public"
    elif cancel:
        law = 'cancel-filter-public'
    elif wide:
        law = 'residue-wide-public'
    elif residue:
        law = 'residue-filter-public'
    elif joint:
        law = 'joint-filter-public'
    elif distant:
        law = 'cdf-distant-public'
    elif cutoff:
        law = 'cdf-window-public'
    return compare_rows('shifted-filter-public' if shifted else law, seed, rows,
                        lambda p: predictions[json.dumps(p, sort_keys=True)])


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--seed', type=int, default=1494001)
    parser.add_argument('--subset')
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--edge', action='store_true')
    mode.add_argument('--release', action='store_true')
    mode.add_argument('--health', action='store_true')
    mode.add_argument("--boundary", action="store_true")
    mode.add_argument('--cancel', action='store_true')
    mode.add_argument('--wide', action='store_true')
    mode.add_argument('--residue', action='store_true')
    mode.add_argument('--joint', action='store_true')
    mode.add_argument('--distant', action='store_true')
    mode.add_argument('--cutoff', action='store_true')
    mode.add_argument('--shifted', action='store_true')
    mode.add_argument('--diffuse', action='store_true')
    args = parser.parse_args()
    print(json.dumps(run(args.seed, args.subset, diffuse=args.diffuse, shifted=args.shifted, cutoff=args.cutoff, distant=args.distant, joint=args.joint, residue=args.residue, wide=args.wide, cancel=args.cancel, boundary=args.boundary, health=args.health, release=args.release, edge=args.edge), indent=2))
