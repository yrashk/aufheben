"""Compare address generators to the primitive draws they wrap."""
import argparse
import json
from pathlib import Path

import oracle
from reference import g, h


def variants(version, base, prefix):
    word = dict(kind='integer', lo=0, hi=2**64-1)
    yield 'pair', dict(kind='tuple', parts=[word, word])
    yield 'plain', dict(kind='uuid', version=0, allow_nil=False)
    yield 'version', dict(kind='uuid', version=version, allow_nil=False)
    yield 'nullable', dict(kind='uuid', version=0, allow_nil=True)
    yield 'gate', dict(kind='weighted', p=.1)
    yield 'network', dict(kind='ipv4', base=base, prefix=prefix)
    yield 'interval', dict(kind='integer', lo=base, hi=base+2**(32-prefix)-1)
    yield 'mixed', dict(kind='ipv6', mixed=True)
    yield 'family', dict(kind='integer', lo=0, hi=1)


def validate(traces, version):
    def nodes(key):
        return traces[key][i]['choice_nodes']

    changed = None
    for i in range(len(traces['plain'])):
        words = nodes('plain')
        if words != nodes('version'):
            raise ValueError('UUID version changed raw words')
        if words != nodes('pair') and changed is None:
            if i < 10:
                raise ValueError('Tuple diverged before copying')
            changed = i + 1
        if nodes('network') != nodes('interval'):
            raise ValueError('IPv4 network changed interval sampling')
        if nodes('mixed')[:1] != nodes('family'):
            raise ValueError('IP family selector changed')
        if nodes('nullable')[:1] != nodes('gate'):
            raise ValueError('Nil gate changed')
        # Check the variant and version masks independently of uuid.UUID.
        raw = int(traces['plain'][i]['draws'][0], 16)
        if all(n['value'] == 0 for n in words):
            if raw != 1:
                raise ValueError('Unversioned zero must become one')
            raw = 0
        expected = (raw & ~((15 << 76) | (3 << 62))) | (version << 76) | (2 << 62)
        if traces['version'][i]['draws'] != [f'{expected:032x}']:
            raise ValueError('Wrong version or variant mask')
    return changed


def generate(seed, count):
    groups = {}

    def draw(tc):
        s = tc.draw(g.integers(0, 2**64-1)) ^ seed
        budget = tc.draw(g.sampled_from([11, 1, 10, 12, 24, 33]))
        version = tc.draw(g.integers(1, 5))
        prefix = tc.draw(g.integers(0, 32))
        base = tc.draw(g.integers(0, 2**32-1)) & (-1 << (32-prefix))
        traces = {}
        for name, p in variants(version, base, prefix):
            traces[name] = oracle.record(p, s, budget)['trace']
            if len(traces[name]) != budget:
                raise ValueError('Incomplete history')
            groups.setdefault(name, []).append(dict(case=dict(program=p, seed=s, budget=budget)))
        groups['pair'][-1]['first_change'] = validate(traces, version)
        groups['nullable'][-1]['nil_count'] = sum(e['choice_nodes'][0]['value'] for e in traces['nullable'])
        groups['mixed'][-1]['v6_count'] = sum(e['choice_nodes'][0]['value'] for e in traces['mixed'])

    h.run(draw, seed=seed, test_cases=count, database=None, print_blob=False,
          phases=[h.Phase.generate], suppress_health_check=[h.HealthCheck.too_slow])
    return {name: dict(seed=seed, count=count, examples=rows, hegeltest=h.__version__,
                       libhegel=h._native.version()) for name, rows in groups.items()}


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--seed', type=int, required=True)
    parser.add_argument('--count', type=int, required=True)
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    for name, report in generate(args.seed, args.count).items():
        (args.out / f'address-law-{name}.json').write_text(json.dumps(report, indent=2)+'\n')
