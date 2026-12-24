"""Bracket the cutoff above binary64's consecutive integer range."""
from affine_history import run_campaign
from cdf_window import histories, mass


def campaign(seed):
    rows, cases, digest = histories(seed, first_bit=53)
    for history in cases:
        for name, request, result in history:
            p = request['program']
            if name in ('translated', 'control') and mass(p['lo'],p['hi']) >= 1e-13:
                raise ValueError('nonuniform translation')
            if name == 'raw':
                x, = [e for e in result['trace'] if e['phase']=='generate'][-1]['draws']
                if float(x) != x or not p['lo'] + 1 < x < p['hi'] - 1:
                    raise ValueError('expected a representable interior inverse draw')
                y, = result['result']['draws']
                if float(y) == y:
                    raise ValueError('expected an off-grid minimum')
    return rows, cases, digest


if __name__ == '__main__':
    run_campaign(campaign, 1506101, __doc__)
