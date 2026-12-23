import unittest
from unittest.mock import patch

import examples


class ExampleTest(unittest.TestCase):
    def test_catalog(self):
        for row in examples.audit():
            self.assertFalse(row['errors'], row)

    def test_detects_lost_sections_and_wrong_edition(self):
        folder = examples.PORTS / 'julia'
        text = (folder / 'examples/README.md').read_text()
        for name in ('packet', 'quiet', 'receipt'):
            self.assertIn((folder / 'examples' / (name + '.jl')).read_text(), text)
        body = list(examples.split(text))[-1][1]
        check = lambda s: examples.inspect(s, 'fresh-suffix', 'julia')
        self.assertFalse(check(body))
        for fragment in ['### Motivation', '### Run it', '### Break it', '```sh', '```julia']:
            self.assertTrue(check(body.replace(fragment, '')))
        with patch.object(examples, 'contract', return_value=('next', examples.contract()[1])):
            self.assertTrue(check(body))
