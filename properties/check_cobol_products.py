"""Live checks for a built COBOL worker, independent of the Pages build."""
import unittest

from affine_history import measure
import flag_errors
from flag_runs import campaign as flags
from forced_product import campaign as products, product, replay
from mapped_replay import campaign as mapped
from test_wide_replay import report


WORKER = '../implementations/cobol/build/worker'


class CobolProducts(unittest.TestCase):
    def test_published_steps(self):
        for law, generate in [('flag-runs', flags), ('cobol-forced-product', products)]:
            for suffix in ('', '-fresh'):
                with self.subTest(law=law, suffix=suffix):
                    data = report(law+suffix)
                    rows, histories, digest = generate(data['seed'])
                    self.assertEqual((rows, digest), (data['examples'], data['sha256']))
                    self.assertEqual(measure(WORKER, histories), data['workers']['cobol'])
        data = report('cobol-forced-product-mapped')
        self.assertEqual(mapped(data['histories'], WORKER), data['workers']['cobol'])

    def test_shorter_draw(self):
        # F319. The recording alone cannot distinguish these verdicts.
        bound = (False, ())
        program = dict(product(dict(kind='weighted', p=0.0)), fail_at=bound, fail_through=bound)
        nodes = [dict(type='boolean', constraints=dict(p=0.0), value=False, was_forced=True)]
        probe = replay(program, [True], nodes, (False,), 'pass', 0)
        self.assertEqual(measure(WORKER, [[('minimum', *probe)]]),
                         {'minimum': dict(counts={'exact': 1})})

    def test_ordinary_slots(self):
        for suffix in ('', '-fresh'):
            batch = report('flag-errors'+suffix)
            _, _, cases = flag_errors.examples(batch['seed'])
            self.assertEqual(flag_errors.measure(WORKER, cases), batch['workers']['cobol'])
