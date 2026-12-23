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

    def test_api_comment_is_required_in_each_program(self):
        text = (manuals.PORTS / 'python/README.md').read_text()
        comments = [line for line in text.splitlines() if line.startswith('    # ')]
        self.assertGreaterEqual(len(comments), 2)
        for line in comments:
            self.assertTrue(manuals.inspect('python', text.replace(line, '')))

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
                      (package / 'examples/example.blood').read_text())

    def test_gap_cannot_disappear_with_an_edit(self):
        task = dict(task='Replay a property', open=True)
        self.assertTrue(manuals.check_task(task, '', manuals.PORTS, []))
        task = dict(task='Replay a property', test='missing.test',
                    example='replay()', assertion='raised')
        self.assertTrue(manuals.check_task(task, 'replay()', manuals.PORTS, []))

    def test_second_examples_track_source(self):
        for name, source in [('ada', 'trays.adb'), ('nim', 'postage.nim'),
                             ('cobol', 'change.cob'), ('pascal', 'boxes.pas'),
                             ('fortran', 'postage.f90'), ('lira', 'lamp.fi'),
                             ('dart', 'wrap.dart')]:
            with self.subTest(api=name):
                folder = manuals.PORTS / name
                manual = (folder / 'README.md').read_text().split('## Test a function')[1]
                snippet = manual.split('```')[1].split('\n', 1)[1].rstrip()
                self.assertIn(snippet, (folder / 'examples' / source).read_text())
