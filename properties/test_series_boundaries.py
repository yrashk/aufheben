from copy import deepcopy
import json
from pathlib import Path
import unittest

from conformance import compare
from differential import corrupt_selection
from oracle import record
from series_boundaries import BUDGETS, cases, programs


class SeriesBoundaries(unittest.TestCase):
    def test_published_inputs(self):
        report = json.loads((Path(__file__).parent / 'reports/series-boundaries.json').read_text())
        self.assertEqual(report['examples'], [dict(case=c) for c in cases()])
        self.assertEqual(len(report['examples']), 86)

    def test_valid_budget_prefixes(self):
        for p in programs():
            with self.subTest(p=p):
                full = record(p, 42, max(BUDGETS))['trace']
                for budget in BUDGETS:
                    result = record(p, 42, budget)
                    trace = result['trace']
                    self.assertEqual(result['result']['status'], 'pass')
                    self.assertEqual(sum(e['verdict'] == 'pass' for e in trace), budget)
                    # A budget of one disables the initial minimal draw.
                    if budget > 1:
                        self.assertEqual(trace, full[:len(trace)])
                for event in full:
                    nodes = event['choice_nodes']
                    if p['kind'] == 'dependent':
                        a, b, x = event['draws']
                        lo, hi = sorted((a, b))
                        self.assertEqual(nodes[2]['constraints']['min_value'], lo)
                        self.assertEqual(nodes[2]['constraints']['max_value'], hi)
                        self.assertTrue(lo <= x <= hi)
                    elif p['kind'] == 'filter':
                        values = [node['value'] for node in nodes]
                        if event['verdict'] == 'interrupted':
                            self.assertEqual(values, [0, 0, 0])
                            self.assertEqual(event['draws'], [])
                        else:
                            self.assertIn(values, ([1], [0, 1], [0, 0, 1]))
                            self.assertEqual(event['draws'], [1])
                    elif p['kind'] == 'dict':
                        size = len(event['draws'][0])
                        # Exhausting all positions removes the final stop.
                        self.assertEqual(len(nodes), 3*size + (size < len(p['values'])))
                    elif p['kind'] in ('permutation', 'subsequence'):
                        remaining = list(range(len(p['values'])))
                        indices = []
                        for node in nodes:
                            if node['type'] == 'integer':
                                self.assertEqual(node['constraints']['max_value'], len(remaining)-1)
                                indices.append(remaining.pop(node['value']))
                        if p['kind'] == 'subsequence':
                            indices.sort()
                        self.assertEqual(event['draws'], [[p['values'][i] for i in indices]])

    def test_filter_stopping_rules(self):
        for case, status, calls in zip(list(cases())[-2:], ['health_check', 'unsatisfiable'], [50, 459], strict=True):
            result = record(case['program'], case['seed'], case['budget'])
            self.assertEqual(result['result']['status'], status)
            self.assertEqual(len(result['trace']), calls)
            for event in result['trace']:
                self.assertEqual(event['verdict'], 'interrupted')
                self.assertEqual(len(event['choice_nodes']), 3)

    def test_identical_values_do_not_mask_choice_errors(self):
        for p in programs():
            if p['kind'] not in ('subsequence', 'permutation', 'dict', 'filter'):
                continue
            if p['kind'] == 'dict' and p['maximum'] < len(p['values']):
                continue
            with self.subTest(program=p):
                run = record(p, 42, 13)
                changed = deepcopy(run)
                if p['kind'] == 'filter':
                    changed['trace'][0]['choice_nodes'].pop()
                else:
                    corrupt_selection(p, changed['trace'])
                self.assertEqual([e['draws'] for e in run['trace']], [e['draws'] for e in changed['trace']])
                suffix = '.length' if p['kind'] in ('filter', 'dict') else ''
                self.assertEqual(compare(run, changed)['category'], 'generate:.choice_nodes' + suffix)

    def test_repeated_positions(self):
        p = dict(kind='subsequence', values=['a', 'a', 'b'], minimum=1, maximum=3)
        first, second = record(p, 42, 13)['trace'][:2]
        self.assertEqual(first['draws'], [['a']])
        self.assertEqual(second['draws'], [['a', 'a', 'b']])
        nodes = second['choice_nodes']
        self.assertEqual([n['value'] for n in nodes], [True, 0, True, 0, True, 0])
        self.assertEqual([n['constraints']['max_value'] for n in nodes[1::2]], [2, 1, 0])

    def test_count_changes_bounds(self):
        from counted_replay import oracle_check, raw
        p = dict(kind='counted', lo=0, hi=8, sized=True, fail_at=1)
        oracle_check(p, 42, raw([1, 8, 0]), [1, 8])
        oracle_check(p, 42, raw([2, 8, 0]), None)
