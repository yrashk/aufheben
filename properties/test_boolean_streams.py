import json
from pathlib import Path
import unittest

from boolean_streams import copy_cases, generate, oracle, validate


class BooleanStreams(unittest.TestCase):
    def test_saved(self):
        groups = generate(1465061, 48)
        for name, generated in groups.items():
            path = Path(__file__).parent / 'reports' / f'boolean-stream-{name}.json'
            self.assertEqual(generated, json.loads(path.read_text()))
        for name, generated in copy_cases(groups).items():
            path = Path(__file__).parent / 'reports' / f'boolean-copy-{name}.json'
            self.assertEqual(generated, json.loads(path.read_text()))
        rows = groups['weighted']['examples']
        self.assertEqual(sum(e['visible'] for e in rows), 44)
        self.assertEqual({e['case']['budget'] for e in rows}, {1, 2, 3, 5, 8, 10})
        self.assertEqual({e['case']['program']['parts'][-1]['kind'] for e in rows},
                         {'boolean', 'tuple'})

    def test_first_copy(self):
        # Reduced from the forced-prefix disagreement on callback eleven.
        program = dict(kind='tuple', parts=[dict(kind='weighted', p=0.), dict(kind='boolean')])
        run = oracle.record(program, 2, 11)
        self.assertEqual(run['trace'][-1]['draws'], [(False, True)])
        self.assertEqual(run['trace'][:10], oracle.record(program, 2, 10)['trace'])

    def test_entropy_mutants(self):
        # If the first draw is forced, a sampler that takes a word will
        # expose the shifted suffix. A skipped tiny weight does the reverse.
        groups = generate(1465061, 48)
        i = next(i for i, e in enumerate(groups['weighted']['examples'])
                 if e['visible'] and e['case']['program']['parts'][0].get('p') == 5e-324)
        traces = {}
        for name, group in groups.items():
            c = group['examples'][i]['case']
            run = oracle.record(c['program'], c['seed'], c['budget'])
            traces[name] = [e['choice_nodes'] for e in run['trace']]
        for key, skip, other, offset in [('weighted', 1, 'plain', 0), ('forced', 2, 'fair', 1)]:
            mutated = [row[:skip] + alt[offset:] for row, alt in
                       zip(traces[key], traces[other], strict=True)]
            with self.assertRaisesRegex(ValueError, 'shifted|wrong number'):
                validate(traces | {key: mutated}, 0)
