from contextlib import redirect_stderr
import io
import json
from pathlib import Path
import unittest

from mapped_replay import ref, samples, variants, campaign


def report(name):
    return json.loads((Path(__file__).parent / 'reports' / f'tuple-replay-{name}.json').read_text())


class MappedReplay(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.rows = samples(fresh=True)

    def test_shrinking(self):
        rows = json.loads(json.dumps(self.rows))
        self.assertEqual(report('before')['histories'], rows[:17])
        self.assertEqual(report('after')['histories'], rows)
        self.assertEqual(len(set(row['seed'] for row in rows)), len(rows))
        self.assertEqual([r['seed'] for r in rows if not r['accepted']], [2171966])
        for row in rows:
            self.assertGreater(row['attempts'], row['accepted'])

    def test_reference_replay(self):
        for row in self.rows:
            for name, p, blob, value, status in variants(row):
                with self.subTest(seed=row['seed'], variant=name):
                    seen = []

                    def check(tc):
                        pair = tc.draw(ref.compile_generator(p))
                        seen.append(pair)
                        if p['fail_at'] <= pair <= p.get('fail_through', pair):
                            raise ref.Counterexample(pair)

                    exc = ref.Counterexample if status == 'fail' else ref.h.DidNotReproduce
                    with redirect_stderr(io.StringIO()), self.assertRaises(exc):
                        ref.h.run(check, database=None, reproduce_blob=blob)
                    self.assertEqual(seen, [value] * {'error': 0, 'pass': 4, 'fail': 1}[status])

    def test_reference_retry_limit(self):
        tape = self.rows[0]['blob']
        for stop in (1, 3, 4, 5):
            seen = []

            def visit(tc):
                seen.append(tc.draw(ref.compile_generator(self.rows[0]['program'])))
                if len(seen) == stop:
                    raise ref.Counterexample(seen[-1])

            expected = ref.Counterexample if stop <= 4 else ref.h.DidNotReproduce
            with self.assertRaises(expected):
                ref.h.run(visit, test_cases=1, database=None, reproduce_blob=tape)
            self.assertEqual(seen, [(5, 3)] * min(4, stop))

    def test_worker_results(self):
        before, after = [report(name)['workers'] for name in ('before', 'after')]
        self.assertEqual(set(before), {'python', 'python-frontend', 'dart'})
        self.assertEqual(set(before), set(after))
        for k, results in after.items():
            self.assertEqual(set(results), {v[0] for v in variants(self.rows[0])})
            for name, score in results.items():
                self.assertEqual(score, {'matched': len(self.rows)})
                failed = k == 'dart' or name in ('raised', 'below')
                self.assertEqual(before[k][name]['matched'], 0 if failed else 17)
                if failed:
                    self.assertEqual(before[k][name]['first']['index'], 0)
            if k != 'dart':
                script = 'worker.py' if k == 'python' else 'frontend_worker.py'
                self.assertEqual(campaign(self.rows, f'python -S ../implementations/python/{script}'), results)
