import json
from pathlib import Path
import unittest
from unittest.mock import patch

from float_bounds import probes, verify


class BoundaryTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.examples = {item["name"]: item for item in probes()}

    def test_published_probes(self):
        directory = Path(__file__).parent / "reports"
        report = json.loads((directory / "float-bounds-replay.json").read_text())
        self.assertEqual(report["examples"], list(self.examples.values()))
        self.assertEqual(len(report["workers"]), 16)
        self.assertFalse(any(report["workers"].values()))

    def test_distinct_signs_and_payloads(self):
        self.assertEqual(len(self.examples), 36)
        for width in (32, 64):
            for bits in ("7ff0000000000123", "fff8000000000123", "8000000000000000"):
                event = self.examples[f"{width}/{bits}"]["event"]
                self.assertEqual(event["draws"], [["f64", bits]])

    def test_bounds_change_must_invalidate_reproduction(self):
        item = self.examples["32/8000000000000000"]
        self.assertEqual(item["excluded"]["lo"], 0.)
        success = dict(event=item["event"], blob=item["blob"])
        with patch("float_bounds.request", return_value=success):
            self.assertEqual(verify(None, item)["stage"], "changed bounds")

    def test_nan_canonicalization_detected(self):
        item = self.examples["64/7ff8000000000123"]
        changed = dict(item["event"], draws=[["f64", "7ff8000000000000"]])
        with patch("float_bounds.request", return_value=dict(event=changed, blob=item["blob"])):
            self.assertEqual(verify(None, item)["stage"], "replay")
