from collections import Counter
import json
from pathlib import Path
import unittest

from port_overlap import replay_sample, sample


class NewPortTests(unittest.TestCase):
    def test_shared_inputs_and_regressions(self):
        directory = Path(__file__).parent / 'reports'
        report = sample(directory)
        self.assertEqual(json.loads((directory / 'blood-v-shared.json').read_text()), report)
        counts = Counter(x['source'] for x in report['examples'])
        self.assertEqual(counts, {'blood-generation.json': 128, 'v-generation.json': 128,
                                  'blood-copy-before.json': 1, 'v-wide-before.json': 1})
        for name, n, errors in [('blood-generation', 672, 0), ('v-generation', 256, 0),
                                ('blood-copy-before', 64, 25), ('v-wide-before', 256, 2),
                                ('v-collections', 216, 0)]:
            batches = json.loads((directory / f'{name}.json').read_text())['batches']
            self.assertEqual(sum(len(b['inputs']) for b in batches), n)
            self.assertEqual(sum(b['failures'] for b in batches), errors)

    def test_strict_replay_controls(self):
        import hashlib
        directory = Path(__file__).parent / 'reports'
        source = directory / 'blood-v-controls.json'
        self.assertEqual(json.loads(source.read_text()), replay_sample(directory))
        result = json.loads((directory / 'blood-v-replay.json').read_text())
        self.assertEqual(result['sources'], {source.name: hashlib.sha256(source.read_bytes()).hexdigest()})
        self.assertEqual(result['workers'], dict.fromkeys(['blood', 'v'],
                                                         dict(replays=47, changed=47, skipped=17)))
        self.assertRegex(result['revision'], r'^[0-9a-f]{40}$')
