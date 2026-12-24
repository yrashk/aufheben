import base64
import json
from pathlib import Path
import struct
import unittest

from affine_history import measure
from check_endpoints import check_history
import float_collision as law
import oracle
from recheck import replay_difference

STEPS = 'raw collision sign clipped clamp scalar minus_zero plus_zero cancel positive negative'.split()


class Collision(unittest.TestCase):
    def test_reports(self):
        paths = set('python python-frontend cpp cpp-adapted go java typescript racket'.split())
        errors = set('ada pascal fortran c lua cobol kotlin'.split())
        examples = set()
        for suffix, seed in [('', 1578293), ('-fresh', 1578467)]:
            rows, cases, digest = law.campaign(seed)
            examples.update(json.dumps(row, sort_keys=True) for row in rows)
            report = json.loads(Path(f'reports/float-collision{suffix}.json').read_text())
            report = check_history(self, 'float-collision', suffix, report, STEPS)
            self.assertEqual((seed, rows, digest), (report['seed'], report['examples'], report['sha256']))
            self.assertEqual(set(report['workers']), paths | errors)
            for field in ('reverse', 'tail'):
                self.assertEqual({row[field] for row in rows}, {False, True})
            before = json.loads(Path(f'reports/python-float-before/float-collision{suffix}.json').read_text())
            self.assertEqual(before['sha256'],digest)
            self.assertEqual(before['workers'].keys(),report['workers'].keys())
            intermediate = json.loads(Path(f'reports/racket-zero-before/float-collision{suffix}.json').read_text())
            self.assertEqual(intermediate['sha256'],digest)
            self.assertEqual(report['workers'],dict(intermediate['workers'],
                             racket={step:{'counts':{'exact':12}} for step in STEPS}))
            for worker, groups in before['workers'].items():
                current = intermediate['workers'][worker]
                if worker in ('python','python-frontend'):
                    self.assertEqual(current,{step:{'counts':{'exact':12}} for step in STEPS})
                else:
                    self.assertEqual(current,groups)
                self.assertEqual(list(groups), STEPS)
                for name, group in groups.items():
                    if worker in errors:
                        category = 'control:replay:error' if name == 'sign' else 'replay:error'
                    elif name == 'minus_zero' or (worker != 'racket' and name in ('clamp', 'scalar')):
                        category = 'replay:event'
                        diff = group['first']['difference']
                        self.assertIn('.draws', diff['field'])
                        self.assertEqual(diff['candidate'], '0000000000000000')
                    else:
                        category = 'exact'
                    self.assertEqual(group['counts'], {category: 12}, (worker, name))
            self.assertEqual(measure('python -S ../implementations/python/worker.py', cases),
                             report['workers']['python'])
        self.assertEqual(len(examples), 23)

    def test_scalar_clamp_and_changed_predicate(self):
        for name, req, expected in law.probes(**law.examples(1578293)[0]):
            if name not in ('scalar', 'minus_zero', 'plus_zero'):
                continue
            self.assertEqual(req['blob'], 'AAEAAAAC/////////8c=')
            event = dict(expected['trace'][0], phase='generate', verdict='pass')
            tape = base64.b64decode(req['blob'])[1:]
            oracle.validate_float(req['program'], event, tape)
            if name != 'plus_zero':
                mutant = dict(event, draws=[['f64', '0000000000000000']])
                with self.assertRaisesRegex(ValueError, 'wrong float projection'):
                    oracle.validate_float(req['program'], mutant, tape)
            gen = oracle.generator(req['program'])
            bits = int(event['draws'][0][1], 16)
            for mask, error, count in [(0, ValueError, 1), (law.SIGN, law.ref.h.DidNotReproduce, 4)]:
                seen = []

                def body(tc):
                    word, = struct.unpack('<Q', struct.pack('<d', tc.draw(gen)))
                    seen.append(word)
                    if word == bits ^ mask:
                        raise ValueError('sign matched')

                with self.assertRaises(error):
                    law.ref.h.run(body, seed=0, test_cases=1, database=None, reproduce_blob=req['blob'])
                self.assertEqual(seen, [bits]*count)

    def test_equal_callbacks_cannot_exchange_raw_choices(self):
        _, req, result = next(s for s in law.probes(**law.examples(1578293)[0]) if s[0] == 'collision')
        event = result['trace'][0]
        self.assertEqual(*event['draws'][0][:2])
        a, b, tail = event['choice_nodes']
        self.assertLess(b['value'], 0)
        self.assertEqual(2*abs(b['value']), a['value'])
        swapped = dict(event, choice_nodes=[b, a, tail])
        diff = replay_difference(result, dict(event=swapped, blob=req['blob']), exact_blob=True)
        self.assertIn('choice_nodes', diff['field'])
