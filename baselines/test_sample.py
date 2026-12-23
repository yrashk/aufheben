"""The callback sample can grow only by appending complete, disjoint families."""
import unittest
from unittest.mock import patch

from sample import compare, input_hash, PINS, prefix_length


class SampleExtension(unittest.TestCase):
    def setUp(self):
        self.inputs = [dict(family=k, seed=3, program={'kind': k}, budget=1)
                       for k in ('boolean', 'list')]
        self.previous = dict(project='python', revision=PINS['python'], identity={'core': 'v'},
                             inputs_sha256=input_hash(self.inputs[:1]),
                             families={'boolean': dict(counts={'run': 1, 'run_matches': 1})})

    def test_changed_metadata_or_program_rejected(self):
        for update in [dict(project='rust'), dict(revision='changed'), dict(identity={}),
                       dict(families={'boolean': dict(counts={'skipped': 1, 'run': 1})})]:
            with self.assertRaises(ValueError):
                prefix_length(self.previous | update, 'python', {'core': 'v'}, self.inputs)
        for inputs in [self.inputs[:1], self.inputs[::-1], [self.inputs[0]] * 2,
                       [dict(self.inputs[0], seed=4), self.inputs[1]]]:
            with self.assertRaises(ValueError):
                prefix_length(self.previous, 'python', {'core': 'v'}, inputs)

    def test_only_suffix_executes_and_witness_uses_full_index(self):
        with patch('sample.read_identity', return_value={'core': 'v'}), \
             patch('sample.sample_skip', return_value=None), \
             patch('sample.oracle.record', return_value=dict(trace=[], result={'status': 'pass'})), \
             patch('sample.request', return_value={'error': 'probe'}) as request:
            result = compare('python', None, self.inputs, self.previous)
        self.assertEqual(request.call_count, 1)
        self.assertEqual(result['inputs_sha256'], input_hash(self.inputs))
        self.assertEqual(result['families']['boolean'], self.previous['families']['boolean'])
        self.assertEqual(result['families']['list']['run_error']['index'], 1)

    def test_boolean_example_order(self):
        import json
        from pathlib import Path
        from sample import example_inputs
        root = Path(__file__).resolve().parent
        directory = root.parent / 'properties/reports'
        matrix = json.loads((directory / 'boolean-boundaries-matrix.json').read_text())
        paths = [directory / f'boolean-{name}{suffix}.json' for suffix in ('', '-fresh')
                 for name in ('decision', 'endpoints', 'fair')]
        inputs = example_inputs(paths, matrix)
        self.assertEqual(len(inputs), 384)
        self.assertEqual(inputs[1]['seed'], 1464091)
        for key in PINS:
            report = json.loads((root / 'samples/boolean' / (key+'.json')).read_text())
            self.assertEqual(input_hash(inputs), report['inputs_sha256'])
        with self.assertRaises(ValueError):
            example_inputs(paths, dict(matrix, libhegel='changed'))
