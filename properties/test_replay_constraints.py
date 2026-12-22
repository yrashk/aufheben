import json
import math
from pathlib import Path
import unittest
from unittest.mock import patch

from replay_constraints import float_changes, overlap_changes, verify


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

    def test_overlap_splits_at_integer_midpoint(self):
        for lo, hi in [(-2**129, 2**129), (-8, -7), (-8, 7), (0, 9)]:
            part = dict(kind="integer", lo=lo, hi=hi)
            for x in (lo, (lo+hi)//2, (lo+hi)//2+1, hi):
                value = ["integer", str(x)] if abs(x) >= 2**63 else x
                keep, reject = [dict(part, **p) for p in overlap_changes(part, value)]
                self.assertTrue(keep["lo"] <= x <= keep["hi"])
                self.assertFalse(reject["lo"] <= x <= reject["hi"])
                for updated in (keep, reject):
                    self.assertLessEqual(max(lo, updated["lo"]), min(hi, updated["hi"]))

    def test_size_units(self):
        for kind, value in [("text", "🙂"), ("binary", ["bytes", "zw=="])]:
            part = dict(kind=kind, minimum=0, maximum=2)
            keep, reject = overlap_changes(part, value)
            self.assertEqual(keep, dict(maximum=1))
            self.assertEqual(reject, dict(minimum=2, maximum=3))
            part["minimum"] = 2
            self.assertEqual(overlap_changes(part, value), ())

    def test_float_split_respects_signed_zero(self):
        part = dict(kind="float", width=32, lo=-1., hi=1.)
        for value, sign in [(0., 1), (["float", ["integer", str(1 << 63)]], -1),
                            (-0.25, -1), (0.25, 1)]:
            keep, reject = float_changes(part, value)
            for bounds, expected in [(keep, sign), (reject, -sign)]:
                zero = bounds["lo" if expected > 0 else "hi"]
                self.assertEqual(zero, 0.)
                self.assertEqual(math.copysign(1, zero), expected)
