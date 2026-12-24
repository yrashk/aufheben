import copy
import json
from pathlib import Path
import struct
import unittest

import float_transfer as law
from affine_history import measure
from check_endpoints import check_lua
from mixed_campaign import generator
from recheck import replay_difference

STEPS = 'scalar tie wide narrow quiet exclude_nan raw_bound large overflow floor overflow_bound'.split()


class Transfer(unittest.TestCase):
    def test_reports(self):
        paths = set('python python-frontend cpp cpp-adapted go java typescript racket'.split())
        errors = set('ada pascal fortran c lua cobol kotlin'.split())
        examples = set()
        for suffix, seed in [('', 1578101), ('-fresh', 1578259)]:
            rows, cases, digest = law.campaign(seed)
            examples.update(json.dumps(row, sort_keys=True) for row in rows)
            report = json.loads(Path(f'reports/float-transfer{suffix}.json').read_text())
            report = check_lua(self, 'float-transfer', suffix, report, STEPS)
            self.assertEqual((seed, rows, digest), (report['seed'], report['examples'], report['sha256']))
            self.assertEqual(set(report['workers']), paths | errors)
            for key in ('negative', 'reverse', 'odd', 'tail'):
                self.assertEqual({row[key] for row in rows}, {False, True})
            for worker, groups in report['workers'].items():
                self.assertEqual(list(groups), STEPS)
                for step, group in groups.items():
                    category = 'control:replay:error' if step in ('raw_bound','exclude_nan','overflow_bound') else 'replay:error'
                    self.assertEqual(group['counts'], {'exact' if worker in paths else category: 12})
            self.assertEqual(measure('python -S ../implementations/python/worker.py', cases),
                             report['workers']['python'])
        self.assertEqual(len(examples), 23)

    def test_payload_predicate(self):
        for row in law.examples(1578101):
            _, req, _ = next(step for step in law.probes(**row) if step[0] == 'narrow')
            gen = generator(req['program'])
            raw = law.INF | row['payload'] | (law.SIGN if row['negative'] else 0)
            for mask, error, calls in [(0, ValueError, 1), (law.QUIET, law.DidNotReproduce, 4)]:
                seen = []

                def body(tc):
                    value = tc.draw(gen)
                    bits, = struct.unpack('<Q', struct.pack('<d', value[int(row['reverse'])]))
                    seen.append(bits)
                    if bits == raw ^ mask:
                        raise ValueError('payload matched')

                with self.assertRaises(error):
                    law.ref.h.run(body, seed=0, test_cases=1, database=None, reproduce_blob=req['blob'])
                self.assertEqual(seen, [raw]*calls)

    def test_independent_mutations(self):
        _, req, expected = list(law.probes(**law.examples(1578101)[0]))[3]
        self.assertEqual(req['blob'], 'AAMAAAACAQAAAAAA8H8CAAAAEAAA8D8BAA==')
        for field, index, value in [('draws', 0, ['f64','7ff8000000000001']),
                                    ('draws', 1, ['f64','3ff0000010000000']),
                                    ('draws', 2, True), ('choice_nodes', 1, 1.0)]:
            event = copy.deepcopy(expected['trace'][0])
            if field == 'draws':
                event[field][0][index] = value
            else:
                event[field][index]['value'] = value
            diff = replay_difference(expected, dict(event=event, blob=req['blob']), exact_blob=True)
            self.assertEqual(diff['category'], 'replay:event')
            self.assertIn(field, diff['field'])

    def test_stale_controls(self):
        from unittest.mock import patch
        from affine_history import check_step
        _, req, expected = next(step for step in law.probes(**law.examples(1578101)[0])
                                if step[0] == 'raw_bound')
        valid = expected['control'][1]
        ok = dict(event=valid['trace'][0], blob=valid['result']['blob'])
        err = dict(error='rejected')
        for answers, category in [([ok, ok], 'accepted-stale'),
                                  ([err, err], 'control:replay:error'),
                                  ([ok, err, err], 'retry:replay:error')]:
            with patch('affine_history.request', side_effect=answers):
                self.assertEqual(check_step(None, req, expected)['category'], category)
