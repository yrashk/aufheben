import copy
import json
import struct
from pathlib import Path
import unittest

from conformance import compare
from check_float_verdict import prior, before_scalar_cpp
import float_verdict as law
import float_winner

STEPS = 'floor exclude widen cancel endpoint zero strict unordered'.split()
EXACT = {'python','python-frontend','lua'}
IGNORED = {'java','go','typescript','cpp-adapted','racket'}
ERRORS = {'c','cpp','cobol','kotlin','fortran','ada','pascal'}


class FloatVerdict(unittest.TestCase):
    def test_reports(self):
        for suffix, seed in [('',1588101),('-fresh',1588259)]:
            rows, cases, digest = law.campaign(seed)
            report = json.loads(Path(f'reports/float-verdict{suffix}.json').read_text())
            self.assertEqual((seed,rows,digest),(report['seed'],report['examples'],report['sha256']))
            report = prior(self, 'float-verdict', suffix, report, cases)
            self.assertEqual(len(cases),12)
            self.assertEqual({r['width'] for r in rows},{32,64})
            self.assertEqual({r['negative'] for r in rows},{True,False})
            self.assertEqual(set(report['workers']), EXACT | IGNORED | ERRORS)
            for worker, groups in report['workers'].items():
                self.assertEqual(list(groups), STEPS)
                for step, group in groups.items():
                    category = 'exact'
                    if worker in ERRORS:
                        category = 'replay:error'
                    elif worker in IGNORED and step not in ('floor','cancel','zero'):
                        category = 'replay:event'
                    self.assertEqual(group['counts'], {category:12}, (worker,step))

    def test_winners(self):
        inputs, histories, tapes = set(), set(), set()
        for suffix, seed, found, improved in [('',1588691,77,57),('-fresh',1588817,66,42)]:
            rows, cases, digest = float_winner.campaign(seed)
            report = json.loads(Path(f'reports/float-winner{suffix}.json').read_text())
            self.assertEqual((seed,rows,digest),(report['seed'],report['examples'],report['sha256']))
            report = before_scalar_cpp(self, 'float-winner', suffix, report, cases)
            self.assertEqual((len(rows),len(cases),sum(row['improved'] for row in rows)),(128,found,improved))
            self.assertEqual(set(report['workers']), EXACT | IGNORED | ERRORS)
            for worker, groups in report['workers'].items():
                self.assertEqual(list(groups), ['winner','successor'])
                category = 'replay:error' if worker in ERRORS else 'exact'
                for group in groups.values():
                    self.assertEqual(group['counts'], {category:found})
            # Narrowing a binary64 predicate with the generator makes the
            # next threshold collapse onto the previously failing value.
            killed = 0
            for original, (_, req, expected) in cases:
                program = req['program']
                if program['width'] == 32:
                    rounded, = struct.unpack('>f',struct.pack('>f',program['fail_at']))
                    self.assertEqual(law.word(rounded),int(expected['trace'][0]['draws'][0][1],16))
                    self.assertTrue(compare(expected,original[2]))
                    killed += 1
            self.assertEqual(killed,35 if suffix else 43)
            inputs.update(json.dumps(row,sort_keys=True) for row in rows)
            histories.update(json.dumps(c,sort_keys=True) for c in cases)
            tapes.update(c[0][1]['blob'] for c in cases)
        self.assertEqual((len(inputs),len(histories),len(tapes)),(255,143,85))

    def test_signed_and_unordered(self):
        runs = {k:v for k,_,v in law.probes(128,0,1,True,32)}
        self.assertEqual(runs['floor']['result']['blob'],'AAEAAAACAAAAAAAA8Ec=')
        self.assertEqual(runs['zero']['result']['blob'],'AAEAAAACAAAAAAAAAIA=')
        self.assertEqual(runs['cancel']['trace'][0]['draws'],[['f64','0000000000000000']])
        for name in STEPS:
            original = runs[name]
            altered = copy.deepcopy(original)
            event = altered['trace'][0]
            event['verdict'] = 'pass' if event['verdict']=='fail' else 'fail'
            self.assertTrue(compare(original,altered))
