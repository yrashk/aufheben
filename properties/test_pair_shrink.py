from collections import Counter
import hashlib
import json
import subprocess
import sys
import unittest
from unittest.mock import patch

from pair_shrink import ROOT, REPORTS, campaign, check, expected


class PairShrink(unittest.TestCase):
    def test_campaign(self):
        frozen = json.loads((REPORTS / 'pair-shrink.json').read_text())
        before = json.loads((REPORTS / 'pair-shrink-before.json').read_text())
        current = campaign()
        self.assertEqual(current['cases'], frozen['cases'])
        self.assertEqual(current['workers'], frozen['workers'])
        for k in ('hegeltest', 'libhegel'):
            self.assertEqual(current[k], frozen[k])
            self.assertEqual(before[k], frozen[k])
        for k in ('binding', 'core'):
            self.assertEqual(current['baseline'][k], frozen['baseline'][k])
        cases = current['cases']
        inputs = json.dumps([r['case'] for r in cases], sort_keys=True).encode()
        self.assertEqual(hashlib.sha256(inputs).hexdigest(), before['inputs_sha256'])
        history = json.loads((REPORTS / 'tuple-replay-after.json').read_text())['histories']
        self.assertEqual([r['digest'] for r in cases if r['group'] == 'historical'],
                         [r['digest'] for r in history])
        groups = Counter(r['group'] for r in cases)
        self.assertEqual(groups, dict(historical=29, extended=47, fresh=154))
        self.assertEqual(sum(r['status'] == 'fail' for r in cases), 223)
        self.assertEqual(sum(bool(r['interrupted']) for r in cases), 20)
        self.assertEqual(sum(r['attempts'] for r in cases), 11111)
        self.assertEqual(sum(bool(r['accepted']) for r in cases), 215)
        for worker, rows in current['workers'].items():
            for name, count in groups.items():
                self.assertEqual(rows[name], {'matched': count})
                if worker != 'original':
                    old = before['workers'][worker][name]
                    passes = sum(r['group'] == name and r['status'] == 'pass' for r in cases)
                    self.assertEqual(old['matched'], passes if worker == 'python' else 0)
                    self.assertEqual(cases[old['first']['index']]['group'], name)

    def test_unreachable_price_threshold(self):
        import oracle
        from mapped_replay import program
        p = program(2, 1, False, [5, 4])
        case = dict(program=p, seed=42, budget=20)
        run = oracle.record(p, 42, 20)
        self.assertEqual(run['result']['draws'], [(7, 1)])
        self.assertEqual([b for event in run['trace'] for a, b in event['draws'] if a == 5],
                         [1, 3, -1])
        wire = json.loads(json.dumps(dict(trace=run['trace'], result=run['result'])))
        for script in ('worker.py', 'frontend_worker.py'):
            cmd = [sys.executable, '-S', ROOT/'implementations/python'/script]
            with subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as w:
                self.assertIsNone(check(w, case, wire, True))
                w.stdin.close()

    def test_same_minimum_does_not_hide_a_missing_probe(self):
        case = json.loads((REPORTS / 'pair-shrink.json').read_text())['cases'][0]['case']
        run = expected(case)
        self.assertEqual(run['result']['draws'], [[5, 3]])
        trace = run['trace']
        self.assertEqual([e['draws'][0] for e in trace if e.get('accepted')],
                         [[13, 1], [7, 1], [5, 3]])
        for index, event in enumerate(trace):
            if event['phase'] == 'shrink' and event['draws'] in ([[1, 19]], [[3, 19]]):
                break
        else:
            self.fail('missing scaling probes')
        for changed in (trace[:index] + trace[index+1:],
                        trace[:index] + [dict(event, accepted=True)] + trace[index+1:]):
            with patch('pair_shrink.request', return_value=dict(run, trace=changed)):
                self.assertIsNotNone(check(None, case, run, False))
