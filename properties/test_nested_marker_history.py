import copy
import hashlib
import json
import unittest

from nested_marker_history import campaign, validate_composed_draw
from recheck import cases, restore_seed
from test_wide_replay import DIRECTORY, report


class NestedMarkers(unittest.TestCase):
    def test_histories(self):
        seen = set()
        steps = ['prefix', 'extended', 'nested', 'replace', 'project', 'repair']
        paths = {'lua', 'java', 'kotlin', 'racket', 'python', 'python-frontend'}
        for seed, suffixes in [(1483001, ['', '-before', '-control']), (1483149, ['-fresh'])]:
            examples, histories, digest = campaign(seed)
            for history in histories:
                self.assertEqual([s for s, _, _ in history], steps)
                seen.update(json.dumps(req, sort_keys=True) for _, req, _ in history)
            for suffix in suffixes:
                saved = report('nested-marker-history'+suffix)
                self.assertEqual((saved['examples'], saved['seed'], saved['sha256']),
                                 (examples, seed, digest))
                self.assertEqual(set(saved['workers']),
                                 {'kotlin-high-byte'} if suffix == '-control' else paths)
                for path, groups in saved['workers'].items():
                    self.assertEqual(set(groups), set(steps))
                    for step, group in groups.items():
                        category = 'exact'
                        if suffix == '-before' and path == 'kotlin':
                            category = 'worker' if step in steps[:2] else 'replay:error'
                        if suffix == '-before' and path == 'racket' and step == 'replace':
                            category = 'replay:error'
                        if suffix == '-control' and step in steps[:2]:
                            category = 'generate:.choice_nodes'
                        self.assertEqual(group['counts'], {category: 10})
            _, request, result = histories[0][2]
            for change in [{'was_forced': False}, {'value': 1}, {'type': 'integer'}]:
                event = copy.deepcopy(result['trace'][0])
                event['choice_nodes'][0].update(change)
                with self.assertRaises(ValueError):
                    validate_composed_draw(request['program'], event)
            event = copy.deepcopy(result['trace'][0])
            event['draws'][0][-1] += 1
            with self.assertRaises(ValueError):
                validate_composed_draw(request['program'], event)
        self.assertEqual(len(seen), 114)

    def test_existing_laws(self):
        for name, count in [('list-schedule', 12), ('list-exhaustion', 6),
                            ('list-precision-filter', 6), ('variable-markers', 48)]:
            for suffix in ['-before', '', '-fresh']:
                main = report(name+('' if suffix == '-before' else suffix))
                saved = report('kotlin-'+name+suffix)
                self.assertEqual(saved['sha256'], main['sha256'])
                groups = saved['workers']['kotlin']
                self.assertEqual(set(groups), set(main['workers']['java']))
                for step, group in groups.items():
                    old = suffix == '-before'
                    if name == 'variable-markers':
                        self.assertEqual((group['matched'], group['different'], group['untested']),
                                         (count, 0, 0) if not old else
                                         (0, 0, count) if step in ('missing', 'kind', 'element')
                                         else (0, count, 0))
                    else:
                        error = 'replay:error' if step in ('full','cut','reopen','repair','omit') else 'worker'
                        self.assertEqual(group['counts'], {error if old else 'exact': count})

    def test_saved_programs(self):
        old = report('kotlin-nested-recheck-before')
        new = report('kotlin-nested-recheck')
        self.assertEqual(old['sources'], new['sources'])
        seen = set()
        self.assertEqual(sum(s['count'] for s in new['sources'].values()), 579)
        for name, meta in new['sources'].items():
            raw = (DIRECTORY/name).read_bytes()
            self.assertEqual(hashlib.sha256(raw).hexdigest(), meta['sha256'])
            inputs = list(cases(json.loads(raw), None))
            self.assertEqual(len(inputs), meta['count'])
            seen.update(json.dumps(restore_seed(req), sort_keys=True) for _, req in inputs)
            self.assertEqual(old['workers']['kotlin'][name]['errors'], len(inputs))
            for path in ('kotlin', 'racket'):
                self.assertEqual(new['workers'][path][name],
                                 dict(matched=len(inputs), errors=0, differences=0))
        self.assertEqual(len(seen), 458)
        before = report('kotlin-nested-1483187-before')['batches']
        reduced, = [f['reduced'] for b in before for f in b['findings']]
        self.assertEqual((reduced['seed'], reduced['budget']), (2784038555190317249, 64))
        for seed in (1483187, 1483319):
            batches = report(f'kotlin-nested-{seed}')['batches']
            self.assertEqual(len(batches), 6)
            for original, batch in zip(before, batches):
                self.assertEqual(batch['family'], original['family'])
                if seed == 1483187:
                    self.assertEqual(batch['inputs'], original['inputs'])
                self.assertGreater(len({x['budget'] for x in batch['inputs']}), 1)
                self.assertEqual((len(batch['inputs']), batch['failures'], batch['findings']),
                                 (24, 0, []))
