"""Refresh workers in a published sample without changing any other evidence."""
import argparse
import json
from pathlib import Path


def merge(previous, update):
    def canonical(value):
        return json.dumps(value, sort_keys=True, allow_nan=False)

    for field in ('seed', 'count', 'hegeltest', 'libhegel', 'inputs'):
        if canonical(previous[field]) != canonical(update[field]):
            raise ValueError(f"Different {field}. Regenerate the complete matrix.")
    workers = previous['workers'].copy()
    revisions = previous.get('revisions', {}).copy()
    families = {x['family'] for x in previous['inputs']}
    for name, rows in update['workers'].items():
        if set(rows) != families:
            raise ValueError(f"Incomplete worker {name}")
        for family, row in rows.items():
            if sum(row[k] for k in ('matched','differences','errors')) != previous['count']:
                raise ValueError(f"Incomplete row {name}/{family}")
        workers[name] = rows
        revision = update.get('revisions', {}).get(name, update['revision'])
        if revision == previous['revision']:
            revisions.pop(name, None)
        else:
            revisions[name] = revision
    return dict(previous, workers=workers, revisions=revisions)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('sample', type=Path)
    parser.add_argument('update', type=Path)
    args = parser.parse_args()
    if args.sample.resolve() == args.update.resolve():
        parser.error('Use a separate file for the new measurements.')
    previous = json.loads(args.sample.read_text())
    update = json.loads(args.update.read_text())
    merged = merge(previous, update)
    for name, rows in update['workers'].items():
        for family, row in rows.items():
            old = previous['workers'].get(name, {}).get(family)
            if old != row:
                before = old['matched'] if old else 'untested'
                print(f"{name}/{family} matches {before} -> {row['matched']}")
    args.sample.write_text(json.dumps(merged, sort_keys=True, indent=1, allow_nan=False)+'\n')


if __name__ == '__main__':
    main()
