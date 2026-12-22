import json
import unittest

from catalog import DOCS, SOURCE, catalog, ports


class CatalogTest(unittest.TestCase):
    def setUp(self):
        self.items = json.loads((DOCS/'properties.json').read_text())
        self.source = SOURCE.read_text()

    def test_each_family_has_current_source(self):
        branches = catalog(self.items, self.source)
        self.assertEqual(len(self.items), len(branches))
        self.assertIn('num', [b.name for b in branches['integer'][1:]])

    def test_documentation_drift(self):
        for items in [self.items[:-1], self.items + self.items[:1],
                      [dict(self.items[0], id='retired'), *self.items[1:]],
                      [dict(self.items[0], description=''), *self.items[1:]]]:
            with self.assertRaises(ValueError):
                catalog(items, self.source)

    def test_moved_lines_are_harmless_but_code_changes_need_review(self):
        catalog(self.items, '\n' + self.source)
        with self.assertRaisesRegex(ValueError, 'Review descriptions'):
            catalog(self.items, self.source.replace('lo = num(-100, 50)', 'lo = num(-99, 50)'))

    def test_wrong_dispatch_key(self):
        with self.assertRaisesRegex(ValueError, 'source differs'):
            catalog(self.items, self.source.replace('if family == "wide":', 'if family == "wrong":'))

    def test_source_and_baseline_coverage(self):
        data = json.loads((DOCS/'ports.json').read_text())
        ports(data)
        for missing in ('racket', 'hiasinho'):
            with self.assertRaises(ValueError):
                ports([p for p in data if missing not in (p['directory'], p['baseline'])])

    def test_matrix_for_every_property(self):
        from build import matrix, matrix_data
        ids = {item['id'] for item in self.items}
        labels, report = matrix_data(ports(json.loads((DOCS/'ports.json').read_text())), ids)
        self.assertTrue({'cpp', 'cpp-adapted'} <= labels.keys())
        for family in ids:
            html = matrix(family, labels, report)
            self.assertIn('<details class="matrix">', html)
            self.assertEqual(html.count('<th scope="row">'), len(labels))
            self.assertEqual(html.count('class="evidence"'), sum(
                bool(worker.get(family, {}).get(key))
                for worker in report['workers'].values() for key in ('errors', 'differences')))
