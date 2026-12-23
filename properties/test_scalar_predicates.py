import unittest
from copy import deepcopy

from scalar_predicates import check, probes


class ScalarPredicates(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.cases = list(probes())

    def test_transformed_draw_has_original_tape(self):
        self.assertEqual([req['program']['kind'] for req, *_ in self.cases], ['integer', 'affine'])
        for i, (req, _, _, expected) in enumerate(self.cases):
            event = expected['trace'][-1]
            self.assertEqual(event['draws'], [i])
            self.assertEqual(event['choice_nodes'][0]['value'], 0)
            response = dict(event=event, blob=req['blob'])
            self.assertEqual(check(response, expected, 'fail'), 'fail')
            with self.assertRaises(ValueError):
                check(response, expected, 'removed')
            with self.assertRaises(ValueError):
                check(response, expected, 'pass')
            fixed = deepcopy(response)
            fixed['event']['verdict'] = 'pass'
            self.assertEqual(check(fixed, expected, 'pass'), 'pass')
            fixed['event']['choice_nodes'].clear()
            with self.assertRaises(ValueError):
                check(fixed, expected, 'pass')

    def test_decoder_error_is_never_a_verified_pass(self):
        response = {'error': 'did not reproduce'}
        expected = self.cases[0][-1]
        self.assertEqual(check(response, expected, 'removed'), 'rejected')
        self.assertIn('unverified', check(response, expected, 'pass'))
        with self.assertRaises(ValueError):
            check(response, expected, 'fail')
