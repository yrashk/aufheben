import json
import unittest
from unittest.mock import patch

import manuals


class BindingManualTest(unittest.TestCase):
    def test_all_apis_are_current(self):
        rows = list(manuals.audit())
        self.assertEqual(len(rows), len(json.loads((manuals.ROOT/'docs/ports.json').read_text())))
        for row in rows:
            self.assertFalse(row['errors'], row)

    def test_edition_and_new_task_apply_to_every_api(self):
        edition, tasks = manuals.contract()
        for change in ((str(int(edition) + 1), tasks),
                       (edition, {**tasks, 'Generate a sequence': ['native', 'sh']})):
            with patch.object(manuals, 'contract', return_value=change):
                self.assertTrue(all(row['errors'] for row in manuals.audit()))

    def test_invalid_manual_fails(self):
        source = (manuals.PORTS / 'python/README.md').read_text()
        for old, new in [
            ('## Run it', '## Verification'),
            ('## Run it', '## Set up'),
            ('## Run it', '### Run it'),
            ('cd implementations/python', 'cd implementations/racket'),
            ('```python', '```sh'),
            ('```python', '```text'),
            ('## See it fail', '## See it fail\n\nRead [the revision](https://github.com/)'),
        ]:
            with self.subTest(change=new):
                self.assertTrue(manuals.inspect('python', source.replace(old, new, 1)))

    def test_named_operation_is_in_the_package_when_linked(self):
        package = manuals.PORTS / 'blood'
        second = (package / 'README.md').read_text().split('## Test a function')[1]
        self.assertIn(second.split('```blood\n')[1].split('```')[0],
                      (package / 'example.blood').read_text())
