"""Run the supplied and generated float tuple replays against built workers."""
import argparse
import json
from pathlib import Path

from affine_history import measure
import float_product
import float_product_search


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--worker', nargs=2, action='append', required=True)
    args = parser.parse_args()
    histories = []
    expected = {}
    for law in (float_product, float_product_search):
        slug = law.__name__.replace('_','-')
        for suffix in ('','-fresh'):
            saved = json.loads(Path(f'reports/{slug}{suffix}.json').read_text())
            rows, cases, digest = law.campaign(saved['seed'])
            if rows != saved['examples'] or digest != saved['sha256']:
                raise ValueError((slug, suffix, 'changed inputs'))
            histories.extend(cases)
            for step, _, _ in cases[0]:
                expected[step] = expected.get(step,0)+len(cases)
    for name, command in args.worker:
        checks = histories.copy()
        counts = expected.copy()
        if name == 'java':
            # An invalid threshold makes the comparator throw after the draw.
            # A normal failing replay must work before and after the error.
            _, req, result = histories[0][0]
            invalid = dict(req,program=dict(req['program'],fail_at=['invalid']))
            checks.append([('origin',invalid,dict(control=(req,result),retry=True))])
            counts['origin'] = 1
        groups = measure(command, checks)
        for step, count in counts.items():
            if groups[step]['counts'] != {'exact':count}:
                raise ValueError((name,step,groups[step]))
        print(name, sum(counts.values()), 'checks matched')


if __name__ == '__main__':
    main()
