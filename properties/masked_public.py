"""Check callbacks and exception arguments for both projected mask searches."""
import argparse
import json

from diffuse_copy_public import public_values
from masked_distance import campaign
from stacked_replay import compare_rows


def run(seed, compact=False, subset=None, *, boundary=False, giant=False, giant_edge=False):
    if giant_edge:
        from giant_boundary import campaign as edge
        _, cases, _ = edge(seed)
        law = 'giant-boundary'
    elif giant:
        from giant_translation import campaign as translated
        _, cases, _ = translated(seed)
        law = 'giant-translation'
    elif boundary:
        from masked_boundary import campaign as limits
        _, cases, _ = limits(seed)
        law = 'masked-boundary'
    else:
        _, cases, _ = campaign(seed, compact)
        law = 'masked-compact' if compact else 'masked-distance'
    rows, predictions = [], {}
    for history in cases:
        for name, q, result in history:
            if subset not in (None, name):
                continue
            q, result = public_values(q), public_values(result)
            rows.append((name, q))
            calls = [e['draws'] for e in result['trace']]
            repair = name.endswith('_repair')
            status = calls[-1] if result['trace'][-1]['verdict'] == 'fail' else 'returned'
            predictions[json.dumps(q, sort_keys=True)] = dict(
                calls=calls*4 if repair else calls, status='miss' if repair else status)
    if not rows:
        raise ValueError('unknown subset')
    return compare_rows(law+'-public', seed, rows, lambda q: predictions[json.dumps(q, sort_keys=True)])


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--seed', type=int, default=1505101)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--compact', action='store_true')
    mode.add_argument('--boundary', action='store_true')
    mode.add_argument('--giant', action='store_true')
    mode.add_argument('--giant-edge', action='store_true')
    parser.add_argument('--subset')
    print(json.dumps(run(**vars(parser.parse_args())), indent=2))
