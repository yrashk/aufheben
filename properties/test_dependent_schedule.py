import copy
import json
from pathlib import Path
import unittest

from dependent_schedule import BUDGETS, generate, validate
from oracle import record, validate_dependent


class DependentSchedule(unittest.TestCase):
    def test_published_schedules(self):
        directory = Path(__file__).parent / 'reports'
        source = json.loads((directory / 'dependent-meetings.json').read_text())
        schedules = generate(source)
        self.assertEqual(schedules, json.loads((directory / 'dependent-schedule.json').read_text()))
        self.assertEqual(len(schedules['examples']), 42)
        self.assertEqual(len({x['family'] for x in schedules['examples']}), 6)
        for family in {x['family'] for x in schedules['examples']}:
            rows = [x['case'] for x in schedules['examples'] if x['family'] == family]
            self.assertEqual([x['budget'] for x in rows], list(BUDGETS))
            self.assertEqual(len({x['seed'] for x in rows}), 1)

    def test_stale_bounds_and_wrong_start(self):
        p = dict(kind='dependent', lo=-100, hi=94)
        runs = {n: record(p, 15755400384261513943, n)['trace'] for n in BUDGETS}
        validate(runs)
        self.assertEqual([x['draws'] for x in runs[11][-2:]], [[16, -4, -3], [16, 16, 16]])
        stale = copy.deepcopy(runs[11][-1])
        stale['choice_nodes'][2]['constraints'] = runs[10][-1]['choice_nodes'][2]['constraints']
        with self.assertRaises(ValueError):
            validate_dependent(p, stale)
        with self.assertRaisesRegex(ValueError, 'prefix'):
            validate(runs | {1: runs[2][:1]})
        with self.assertRaisesRegex(ValueError, 'prefix'):
            validate(runs | {11: runs[10] + [stale]})
