import unittest
from merge_matrix import merge


class MatrixRefreshTests(unittest.TestCase):
    def setUp(self):
        rows = {'sample': dict(matched=1, differences=0, errors=0)}
        self.report = dict(seed=1, count=1, hegeltest='a', libhegel='b',
                           inputs=[dict(family='sample',seed=1)], revision='base',
                           workers={'a':rows, 'b':rows}, revisions={'a':'old', 'b':'keep'})
        self.update = dict(self.report, workers={'a':rows}, revision='new', revisions={})

    def test_revision_for_each_worker(self):
        self.assertEqual(merge(self.report, self.update)['revisions'], {'a':'new','b':'keep'})
        self.update['revision'] = 'base'
        self.assertEqual(merge(self.report, self.update)['revisions'], {'b':'keep'})

    def test_incompatible_evidence(self):
        for change in [dict(seed=2),dict(libhegel='c'),dict(inputs=[dict(family='sample',seed=True)]),
                       dict(workers={'a':{}}),dict(count=3)]:
            with self.assertRaises(ValueError):
                merge(self.report, dict(self.update, **change))
