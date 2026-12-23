from collections import Counter
import hashlib
import json
from pathlib import Path
import unittest

from scalar_matrix import compare, examples, ref


class ScalarMatrix(unittest.TestCase):
    def test_published_probes(self):
        directory = Path(__file__).parent / 'reports'
        cohort = json.loads((directory / 'clever-original-matrix.json').read_text())['workers']
        ref.corpus(seeds=())
        for stage in ('before', 'after', 'fresh'):
            path = directory / f'scalar-tapes-{stage}.json'
            with self.subTest(path=path):
                data = json.loads(path.read_text())
                self.assertEqual(data['hegeltest'], ref.h.__version__)
                self.assertEqual(data['libhegel'], ref.h._native.version())
                samples = list(examples(data['seed'], data['cases']))
                raw = json.dumps(samples, sort_keys=True, allow_nan=False).encode()
                self.assertEqual(data['sha256'], hashlib.sha256(raw).hexdigest())
                self.assertEqual(data['counts'], Counter(c['mode'] for c in samples))
                self.assertEqual(data['workers'].keys(), cohort.keys())
                witnesses = {}
                for row in data['workers'].values():
                    if stage != 'before':
                        self.assertEqual(row['differences'], {})
                    self.assertTrue(all(type(n) is int and n >= 0 for n in row['matched'].values()))
                    totals = Counter(row['matched'])
                    for key, diff in row['differences'].items():
                        index = diff['index']
                        sample = samples[index]
                        self.assertEqual(key, sample['mode'] + '/' + sample['variant'])
                        self.assertTrue(diff['difference']['category'])
                        self.assertGreater(diff['count'], 0)
                        totals[sample['mode']] += diff['count']
                        witnesses[str(index)] = sample
                    self.assertEqual(totals, data['counts'])
                self.assertEqual(witnesses, data['witnesses'])

    def test_repaired_requires_passing_event_and_consumed_payload(self):
        sample = next(c for c in examples(1452225, 1) if c['mode'] == 'repaired')
        response = dict(event=sample['event'], blob=sample['blob'])
        self.assertIsNone(compare(sample, response))
        self.assertTrue(compare(sample, dict(error='did not reproduce')))
        self.assertTrue(compare(sample, dict(response, event=dict(sample['event'], verdict='fail'))))
        self.assertTrue(compare(sample, dict(response, blob='AAAAAAA=')))
