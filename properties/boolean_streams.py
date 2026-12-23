"""Check which Boolean draws advance a shared stream inside nested products."""
import argparse
import json
import math
from pathlib import Path

from boolean_boundaries import TINY, g, h, oracle


def variants(tc):
    def product(parts):
        return dict(kind='tuple', parts=parts)

    def weighted(p):
        return dict(kind='weighted', p=p)

    fair = dict(kind='boolean')
    prefix = [fair] * tc.draw(g.integers(0, 3))
    suffix = [fair] * tc.draw(g.integers(3, 7))
    cut = tc.draw(g.integers(1, len(suffix)-1))
    nested = tc.draw(g.booleans())
    p = tc.draw(g.sampled_from([TINY, 2.**-65, 0.125, 0.5, 0.875, math.nextafter(1., 0.)]))
    for name, inserts in [('plain', []), ('forced', [weighted(0.), weighted(1.)]),
                          ('fair', [fair]), ('weighted', [weighted(p)])]:
        fields = prefix + inserts + suffix
        if nested:
            i = len(prefix) + len(inserts) + cut
            fields = fields[:i] + [product(fields[i:])]
        yield name, product(fields), len(prefix)


def validate(traces, start):
    """Compare choice tapes after erasing exactly the inserted nodes."""
    changed = False
    for plain, forced, fair, weighted in zip(*(traces[k] for k in
            ('plain', 'forced', 'fair', 'weighted')), strict=True):
        if forced[:start] + forced[start+2:] != plain:
            raise ValueError('Forced draws shifted the stream')
        if fair[:start] != plain[:start] or weighted[:start] != plain[:start]:
            raise ValueError('Prefix changed')
        if fair[start+1:] != weighted[start+1:]:
            raise ValueError('Weighted draw consumed the wrong number of words')
        if fair[:-1] != plain:
            raise ValueError('Extra fair draw changed earlier words')
        changed |= fair[start+1:] != plain[start:]
    return changed


def generate(seed, count):
    groups = {k: [] for k in ('plain', 'forced', 'fair', 'weighted')}
    def body(tc):
        s = tc.draw(g.integers(0, 2**64-1)) ^ seed
        budget = tc.draw(g.sampled_from([1, 2, 3, 5, 8, 10]))
        traces = {}
        for name, program, start in variants(tc):
            case = dict(program=program, seed=s, budget=budget)
            run = oracle.record(program, s, budget)
            traces[name] = [e['choice_nodes'] for e in run['trace']]
            groups[name].append(dict(case=case))
        # Mark schedules where skipping a word changes a visible suffix.
        visible = validate(traces, start)
        for rows in groups.values():
            rows[-1]['visible'] = visible
    h.run(body, seed=seed, test_cases=count, database=None, print_blob=False,
          phases=[h.Phase.generate])
    return {k: dict(seed=seed, count=count, examples=rows,
                    hegeltest=h.__version__, libhegel=h._native.version())
            for k, rows in groups.items()}


def copy_cases(groups):
    """Keep shapes and seeds fixed while entering the copy phase."""
    result = {}
    for key, report in groups.items():
        examples = []
        for row in report['examples']:
            case = dict(row['case'], budget=24)
            oracle.record(case['program'], case['seed'], case['budget'])
            examples.append(dict(case=case))
        result[key] = dict(report, examples=examples)
    return result


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--seed', type=int, default=1465061)
    parser.add_argument('--count', type=int, default=48)
    parser.add_argument('--out', type=Path, required=True)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    groups = generate(args.seed, args.count)
    for subset, reports in [('stream', groups), ('copy', copy_cases(groups))]:
        for name, result in reports.items():
            (args.out / f'boolean-{subset}-{name}.json').write_text(json.dumps(result, indent=2)+'\n')
