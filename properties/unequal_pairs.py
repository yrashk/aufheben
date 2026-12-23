"""Give the two fields unequal nonnegative domains, then tighten each on replay."""
import argparse
from collections import Counter
from copy import deepcopy
import json
from pathlib import Path
import subprocess

from conformance import difference, request
from pair_shrink import ROOT, campaign, generate


def inputs():
    seen = set()
    for group, seed, count in [('initial', 1473601, 80), ('fresh', 1473727, 200)]:
        for i, case in enumerate(generate(seed, count)):
            left, right = fields(case['program'])
            for field in (left, right):
                field['lo'] = 0
                if 'scale' in field:
                    field['scale'] = abs(field['scale'])
            right['hi'] = left['hi']*3 if i % 2 else left['hi']//3
            key = json.dumps(case, sort_keys=True)
            if key not in seen:
                seen.add(key)
                yield group, json.loads(key)


def fields(p):
    left, right = p['parts']
    return left, right['parts'][0] if right['kind'] == 'tuple' else right


def edits(case, run):
    final = run['trace'][-1]
    blob = run['result']['blob']
    first, second = final['draws'][0]
    for name in ('original', 'raised', 'singleton', 'exclude-left', 'exclude-right'):
        p = deepcopy(case['program'])
        event = deepcopy(final)
        if name == 'raised':
            p['fail_at'] = [first+1, second]
            event['verdict'] = 'pass'
        elif name == 'singleton':
            for field, node in zip(fields(p), event['choice_nodes'], strict=True):
                field['lo'] = field['hi'] = node['value']
                node['constraints'].update(min_value=node['value'], max_value=node['value'])
        elif name.startswith('exclude'):
            i = int(name == 'exclude-right')
            fields(p)[i]['hi'] = final['choice_nodes'][i]['value'] - 1
            if fields(p)[i]['hi'] < 0:
                raise ValueError('invalid exclusion domain')
        yield name, dict(op='replay', blob=blob, program=p), dict(event=event, blob=blob)


def replays(worker, case, run):
    """Only a complete replay earns credit for rejecting an incompatible bound."""
    for name, message, expected in edits(case, run):
        got = request(worker, message)
        if name.startswith('exclude'):
            if 'error' not in got:
                return name, 'accepted an out-of-bounds integer'
        else:
            diff = difference(expected, got)
            if diff:
                return name, diff


def run(root=ROOT, dart=None):
    extra = {'dart': [dart, ROOT/'implementations/dart/worker.dart']} if dart else {}
    return campaign(root, baseline=root == ROOT, cases=inputs(), replay_only=extra,
                    replay_check=replays)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', type=Path, required=True)
    parser.add_argument('--dart', type=Path)
    parser.add_argument('--root', type=Path, default=ROOT)
    args = parser.parse_args()
    data = run(args.root, args.dart)
    data['revision'] = subprocess.check_output(['git', '-C', args.root, 'rev-parse', 'HEAD'], text=True).strip()
    print(Counter(r['group'] for r in data['cases']), data['workers'])
    args.out.write_text(json.dumps(data, indent=2)+'\n')
