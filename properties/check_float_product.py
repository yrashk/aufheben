"""Run the supplied and generated float tuple histories against built workers."""
import argparse
import json
from pathlib import Path

from affine_history import measure
import float_product
import float_product_search
import mixed_order
import tuple_ties
import overflow_order
import subnormal_stream


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--worker', nargs=2, action='append', required=True)
    args = parser.parse_args()
    histories = []
    expected = {}
    for law in (float_product, float_product_search, mixed_order, tuple_ties, overflow_order, subnormal_stream):
        slug = law.__name__.replace('_','-')
        for suffix in ('','-fresh'):
            saved = json.loads(Path(f'reports/{slug}{suffix}.json').read_text())
            rows, cases, digest = law.campaign(saved['seed'])
            if rows != saved['examples'] or digest != saved['sha256']:
                raise ValueError((slug, suffix, 'changed inputs'))
            # Keep equal subset names in different laws and batches separate.
            labels = [step for step,_,_ in cases[0]]
            if len(labels)!=len(set(labels)):
                raise ValueError((slug,suffix,'duplicate subset'))
            for steps in cases:
                if [step for step,_,_ in steps]!=labels:
                    raise ValueError((slug,suffix,'changed subsets'))
                histories.append([(f'{slug}{suffix}/{step}',req,result) for step,req,result in steps])
            for step in labels:
                expected[f'{slug}{suffix}/{step}'] = len(cases)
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
