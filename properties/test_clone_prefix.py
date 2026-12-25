import json
from pathlib import Path
import unittest

from clone_prefix import probes
from differential import h


class PrefixReplay(unittest.TestCase):
    def test_reference_and_published_probes(self):
        examples = [case for case, _ in probes()]
        self.assertEqual(len(examples), 42)
        self.assertEqual(sum('extra' in case for case in examples), 12)
        self.assertEqual([case['draws'] for case in examples[:5]],
                         [[], [9], [9, True], [9, True], [9, True, -1]])
        for suffix in ('-before', '', '-new', '-dotnet', '-four'):
            path = Path(__file__).parent / 'reports' / f'clone-prefix{suffix}.json'
            report = json.loads(path.read_text())
            self.assertEqual(report['hegeltest'], h.__version__)
            self.assertEqual(report['libhegel'], h._native.version())
            self.assertEqual(report['cases'], examples)
            self.assertRegex(report['revision'], '^[a-f0-9]{40}$')
            for name, row in report['workers'].items():
                errors = []
                if suffix == '-before':
                    if name in ('go', 'ruby', 'ruby-meganemura-adapted'):
                        errors = [i for i, case in enumerate(examples) if case.get('stop', 5)<5]
                    elif name == 'python':
                        errors = [i for i, case in enumerate(examples) if case.get('draws')==[]]
                self.assertEqual(row['matched'], len(examples)-len(errors), name)
                self.assertEqual([diff['index'] for diff in row['differences']], errors, name)
                self.assertTrue(all(diff['category']=='replay:error' for diff in row['differences']))

    def test_mixed_schedules(self):
        from stream_mutations import cases
        path = Path(__file__).parent / 'reports/stream-mutations.json'
        examples = json.loads(path.read_text())['examples']
        self.assertEqual(examples, [dict(case=c) for c in cases()])

    def test_reduced_streams(self):
        from stream_witnesses import REPORTS, collect
        historical = json.loads((REPORTS / 'stream-witnesses.json').read_text())
        saved = json.loads((REPORTS / 'stream-witnesses-28.json').read_text())
        self.assertEqual(len(historical['examples']), 24)
        self.assertEqual(historical['examples'], [e for e in saved['examples']
                         if e['source'] != 'pharo-survey-before.json'])
        self.assertEqual(len(saved['examples']), 28)
        import hashlib
        path = REPORTS / 'stream-witnesses-29.json'
        current = json.loads(path.read_text())
        self.assertEqual(current, collect())
        rows = current['examples']
        self.assertEqual(len(rows), 29)
        self.assertEqual(saved['examples'], [r for r in rows
                         if r['source'] != 'python-child-freeze-before.json'])
        self.assertEqual(len({json.dumps(r['case'],sort_keys=True) for r in rows}), 28)
        matrix = json.loads((REPORTS / 'stream-29.json').read_text())
        source = matrix['sources'][path.name]
        self.assertEqual(source['sha256'], hashlib.sha256(path.read_bytes()).hexdigest())
        self.assertEqual(source['count'], len(rows))
        for worker in ('python', 'python-frontend', 'racket'):
            self.assertEqual(matrix['workers'][worker][path.name],
                             dict(matched=len(rows), differences=0, errors=0))
