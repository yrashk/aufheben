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
