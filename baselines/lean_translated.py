"""Compare translated scalar choices with Lean's pinned core directly."""
import argparse
import json
from pathlib import Path

from lean_seam import DEFAULT, ROOT, check, direct, oracle


def compare(cache):
    directory = ROOT / 'properties/reports'
    sources = [json.loads((directory/f'translate-integer-{side}.json').read_text())
               for side in ('near', 'far')]
    inputs = [row['case'] for data in sources for row in data['examples']]
    # Reduce to one draw on a two-value interval.
    probe = dict(program=dict(kind='integer', lo=2**129, hi=2**129+1), seed=0, budget=1)
    inputs.append(probe)
    runs = [(x, oracle.record(x['program'], x['seed'], x['budget'])) for x in inputs]
    observed = []

    def capture(mode, actual, expected):
        observed.append([e['draws'][0] for e in actual['trace']])

    result = check('lean', cache, runs, capture)
    raw = direct(cache, inputs)
    if raw != observed or any(len(xs) != x['budget'] for xs, x in zip(raw, inputs, strict=True)):
        raise ValueError('binding or callback count differed from 0.43.1')
    result['direct_core'] = dict(matches=len(raw), calls=sum(map(len,raw)))
    result['probe'] = dict(request=probe, original=observed[-1], direct=raw[-1],
                           oracle=runs[-1][1]['trace'][0]['draws'])
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--cache', type=Path, default=DEFAULT)
    print(json.dumps(compare(parser.parse_args().cache.resolve()), sort_keys=True, indent=2))
