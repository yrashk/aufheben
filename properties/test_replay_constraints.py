import json
from pathlib import Path
import unittest
from unittest.mock import patch

from replay_constraints import verify


class ConstraintControls(unittest.TestCase):
    def setUp(self):
        report = Path(__file__).parent / "reports/replay-constraints.json"
        self.case = json.loads(report.read_text())["cases"][0]
        self.result = dict(event=self.case["event"], blob=self.case["blob"])

    def test_stale_constraints(self):
        with patch("replay_constraints.request", return_value=self.result):
            with self.assertRaisesRegex(ValueError, "changed choices"):
                verify(None, self.case)

    def test_reject_all(self):
        with patch("replay_constraints.request", return_value=dict(error="unsupported")):
            with self.assertRaisesRegex(ValueError, "original"):
                verify(None, self.case)

    def test_accept_all(self):
        self.case["variants"] = [v for v in self.case["variants"] if not v["accepts"]]
        with patch("replay_constraints.request", return_value=self.result):
            with self.assertRaisesRegex(ValueError, "accepted incompatible"):
                verify(None, self.case)
