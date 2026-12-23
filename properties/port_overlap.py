"""Rebuild the shared scalar sample from pinned Blood and V reports."""
import json
from pathlib import Path
import sys


def sample(directory):
    examples = []
    versions = {}
    for port, regression, family in [('blood', 'copy', 'integer-tails'), ('v', 'wide', 'wide')]:
        for source in [f'{port}-generation.json', f'{port}-{regression}-before.json']:
            report = json.loads((directory / source).read_text())
            for key in ('libhegel', 'hegeltest'):
                if versions.setdefault(key, report[key]) != report[key]:
                    raise ValueError('Different oracle versions')
            for batch in report['batches']:
                if source.endswith('-generation.json'):
                    if batch['family'] not in {'boolean', 'weighted', 'integer', 'wide'}:
                        continue
                    cases = batch['inputs']
                elif batch['family'] == family:
                    cases = [entry['reduced'] for entry in batch['findings']]
                else:
                    continue
                examples.extend(dict(source=source, family=batch['family'], case=c) for c in cases)
    return dict(**versions, examples=examples)


def replay_sample(directory):
    report = json.loads((directory / 'v-generation.json').read_text())
    report['batches'] = [b for b in report['batches'] if b['family'] in ('threshold', 'even')]
    return report


if __name__ == '__main__':
    directory = Path(__file__).parent / 'reports'
    for path, produce in zip(sys.argv[1:], (sample, replay_sample), strict=True):
        Path(path).write_text(json.dumps(produce(directory), indent=2, allow_nan=False) + '\n')
