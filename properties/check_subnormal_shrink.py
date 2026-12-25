"""Compare every candidate and replay in the subnormal shrink campaigns."""
import argparse
import json
from pathlib import Path

from affine_history import measure
import float_zero_search
import subnormal_limit
import subnormal_shrink


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--worker',nargs=2,action='append',required=True)
    args = parser.parse_args()
    for law in (subnormal_limit,subnormal_shrink,float_zero_search):
        slug = law.__name__.replace('_','-')
        for suffix in ('','-fresh'):
            saved = json.loads(Path(f'reports/{slug}{suffix}.json').read_text())
            rows,cases,digest = law.campaign(saved['seed'])
            if rows!=saved['examples'] or digest!=saved['sha256']:
                raise ValueError((slug,suffix,'changed inputs'))
            for name,command in args.worker:
                groups = measure(command,cases)
                if set(groups)!=set(saved['workers'][name]) or any(
                        group['counts']!={'exact':len(cases)} for group in groups.values()):
                    raise ValueError((name,slug,suffix,groups))
                print(name,slug+suffix,len(cases)*len(groups),'checks matched')


if __name__=='__main__':
    main()
