from copy import deepcopy
import json
import unittest

from conformance import compare
import list_exhaustion
import list_precision_filter
from list_schedule import validate
from test_wide_replay import report


class ListExhaustion(unittest.TestCase):
    def test_campaigns(self):
        for module, name, seeds, steps, total in [
            (list_exhaustion, 'list-exhaustion', (1478001, 1478149), {'health', 'exhaust', 'release'}, 33),
            (list_precision_filter, 'list-precision-filter', (0, 1478161), {'accept', 'thirds'}, 24),
        ]:
            distinct = set()
            for fresh, seed in enumerate(seeds):
                rows, histories, digest = module.campaign(seed)
                suffix = '-fresh' if fresh else ''
                variants = [suffix]
                if not fresh:
                    variants.append('-before')
                if module is list_precision_filter:
                    variants.append('-c'+suffix)
                for variant in variants:
                    data = report(name+variant)
                    self.assertEqual((data['seed'], data['examples'], data['sha256']), (seed, rows, digest))
                    self.assertEqual(set(data['workers']), {'c', 'lua', 'java', 'python', 'python-frontend'})
                    for worker, groups in data['workers'].items():
                        self.assertEqual(set(groups), steps)
                        for step, group in groups.items():
                            counts = {'exact': 6}
                            if worker == 'c' and variant == '-before':
                                counts = {'worker': 6} if module is list_exhaustion else {'exact': 3, 'worker': 3}
                            if worker == 'lua' and variant != suffix and step == 'thirds':
                                counts = {'exact': 3, 'generate:.verdict': 3}
                            self.assertEqual(group['counts'], counts)
                            self.assertEqual('first' in group, counts != {'exact': 6})
                for history in histories:
                    distinct.update(json.dumps(request, sort_keys=True) for _, request, _ in history)
            self.assertEqual(len(distinct), total)

    def test_mutations(self):
        row = dict(minimum=1, maximum=2, hi=3, seed=0, budget=11)
        health, exhaust, release = list(list_exhaustion.probes(**row))
        self.assertEqual(compare(health[2], exhaust[2])['category'], 'length:rust:filter_too_much')
        self.assertEqual(compare(release[2], health[2])['category'], 'generate:.verdict')
        _, histories, _ = list_precision_filter.campaign(0)
        for i in (1, 3, 5):
            _, request, run = histories[i][1]
            trace = deepcopy(run['trace'])
            changed = 0
            for e in trace:
                total = sum(e['draws'][0])
                wrapped = (total+2**63) % 2**64 - 2**63
                if bool(total%3) != bool(wrapped%3):
                    changed += 1
                    e['verdict'] = 'reject' if wrapped%3 else 'pass'
            self.assertGreater(changed, 0)
            with self.assertRaisesRegex(ValueError, 'list verdict'):
                validate(request['program'], trace, 11)

    def test_c_rechecks(self):
        for suffix in ('', '-fresh'):
            data = report('c-list-schedule'+suffix)
            self.assertEqual(data['sha256'], report('list-schedule'+suffix)['sha256'])
            self.assertEqual(data['workers']['c'], report('list-schedule'+suffix)['workers']['java'])
            for name in ('list-prefix', 'variable-markers'):
                result = report('c-'+name+suffix)
                for field in ('sha256', 'workers'):
                    previous = report('lua-'+name+suffix)
                    if field == 'workers':
                        self.assertEqual(result[field]['c'], previous[field]['lua'])
                    else:
                        self.assertEqual(result[field], previous[field])
        raw = report('c-list-schedule-raw')
        self.assertEqual(raw['sha256'], report('list-schedule-raw')['sha256'])
        self.assertEqual(raw['workers']['c'], report('list-schedule-raw')['workers']['lua'])
        self.assertEqual(report('c-list-markers')['workers']['c'], dict(matched=21, errors={}))
        for name, source in [('recording-widths', 'scalar-edges'), ('filtered-history', 'filtered-history'),
                             ('affine-history', 'affine-history')]:
            result, previous = report('c-'+name), report('lua-'+source)
            self.assertEqual(result['sha256'], previous['sha256'])
            self.assertEqual(result['workers']['c'], previous['workers']['lua'])

    def test_varied_budget_recheck(self):
        before = report('c-lists-1478251-before')['batches']
        self.assertEqual([b['failures'] for b in before], [0, 0, 0, 3, 0])
        finding, = before[3]['findings']
        self.assertEqual(finding['reduced']['program'], dict(kind='list', minimum=0, maximum=32, lo=0, hi=0))
        self.assertEqual(finding['difference'], dict(category='worker', error='unsupported'))
        for key in ('lua', 'c'):
            data = report(key+'-lists-1478251')
            self.assertEqual((data['seed'], data['cases']), (1478251, 24))
            for old, current in zip(before, data['batches'], strict=True):
                self.assertEqual((current['family'], current['inputs']), (old['family'], old['inputs']))
                self.assertEqual((current['failures'], current['findings']), (0, []))
                self.assertEqual(len(current['inputs']), 24)
                self.assertGreater(len({r['budget'] for r in current['inputs']}), 1)
