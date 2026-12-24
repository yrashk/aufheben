"""Check callback sequences through isolated original and native Python imports."""
import argparse
import json

from dependent_history import campaign, canonical
from stacked_replay import compare_rows


def requests(seed, switch=False):
    if switch:
        from dependent_switch import campaign as wide
        _, histories, _ = wide(seed, wire=False)
    else:
        _, histories, _ = campaign(seed)
    for history in histories:
        for name, request, result in history:
            if 'blob' not in request:
                calls = [e['draws'] for e in result['trace']]
                yield name, request, dict(calls=calls, status='returned')
            else:
                values = result['trace'][0]['draws']
                repaired = name == 'repair'
                yield name, request, dict(calls=[values]*(4 if repaired else 1),
                                          status='miss' if repaired else 'failure')
        if switch and not seed:
            continue
        # Keep the donor's third value when collapsing the endpoints.
        # The invalid draw must never return to the callback.
        x = history[1][2]['trace'][9]['draws'][2]
        y = history[1][2]['trace'][10]['draws'][2]
        stale = dict(history[-1][1], blob=canonical((y, y, x)))
        yield 'stale', stale, dict(calls=[[y, y]]*4, status='miss')


def run(seed, subset=None, switch=False):
    rows, predictions = [], {}
    for name, request, expected in requests(seed, switch):
        if subset is None or name == subset:
            rows.append((name, request))
            predictions[json.dumps(request, sort_keys=True)] = expected
    if not rows:
        raise ValueError('unknown subset')
    return compare_rows('dependent-switch-public' if switch else 'dependent-public', seed, rows,
                        lambda p: predictions[json.dumps(p, sort_keys=True)])


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--seed', type=int, default=1479001)
    parser.add_argument('--subset')
    parser.add_argument('--switch', action='store_true')
    args = parser.parse_args()
    print(json.dumps(run(args.seed, args.subset, args.switch), indent=2))
