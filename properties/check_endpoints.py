"""Replay both histories of each overflow law on a built worker."""
import argparse
import json
from pathlib import Path

from affine_history import measure
import float_collision
import float_plateau
import float_slots
import float_transfer
import zero_projection

REPAIRED = ('cpp', 'cpp-adapted', 'go', 'java', 'typescript')


def check_lua(test, slug, suffix, current, steps):
    """Only Lua moved from unsupported to exact on the mixed replay runs."""
    before = json.loads(Path(f'reports/lua-float-before/{slug}{suffix}.json').read_text())
    for field in ('seed', 'examples', 'sha256', 'hegeltest', 'libhegel'):
        test.assertEqual(before[field], current[field])
    expected = dict(before['workers'], lua={step: {'counts': {'exact': 12}} for step in steps})
    test.assertEqual(current['workers'], expected)
    return before


def check_history(test, slug, suffix, current, steps):
    """Check the repair separately from the earlier Python and Racket repairs."""
    current = check_lua(test, slug, suffix, current, steps)
    before = json.loads(Path(f'reports/endpoint-before/{slug}{suffix}.json').read_text())
    for field in ('seed', 'examples', 'sha256', 'hegeltest', 'libhegel'):
        test.assertEqual(before[field], current[field])
    expected = before['workers'].copy()
    for name in REPAIRED:
        expected[name] = {step: {'counts': {'exact': 12}} for step in steps}
    test.assertEqual(current['workers'], expected)
    return before


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--worker', nargs=2, action='append', required=True,
                        metavar=('NAME', 'COMMAND'))
    args = parser.parse_args()
    for law in (float_collision, zero_projection, float_plateau, float_transfer, float_slots):
        slug = law.__name__.replace('_', '-')
        for suffix in ('', '-fresh'):
            saved = json.loads(Path(f'reports/{slug}{suffix}.json').read_text())
            rows, cases, digest = law.campaign(saved['seed'])
            if rows != saved['examples'] or digest != saved['sha256']:
                raise ValueError((slug, saved['seed'], 'changed inputs'))
            for name, command in args.worker:
                actual = measure(command, cases)
                if actual != saved['workers'][name]:
                    raise ValueError((slug, saved['seed'], name, actual))
                print(slug, saved['seed'], name, sum(map(len, cases)))


if __name__ == '__main__':
    main()
