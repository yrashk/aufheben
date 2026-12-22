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

    def test_width_boundary(self):
        from replay_constraints import width_edit
        part = dict(kind="float", width=64)
        for sign in (-1, 1):
            for x, valid in [(0., True), (2.**-150, False), (2.**-149, True), (2.**128, True)]:
                self.assertEqual(width_edit(part, sign*x), (valid, dict(width=32)))

    def test_width_projections(self):
        from replay_constraints import project_unbounded, width_edit
        report = Path(__file__).parent / "reports/replay-width.json"
        for case in json.loads(report.read_text())["cases"]:
            for edit in case["variants"]:
                i = edit["index"]
                source = case["program"]["parts"][i]
                raw = case["event"]["choice_nodes"][i]["value"]
                self.assertEqual(width_edit(source, raw), (edit["accepts"], edit["patch"]))
                before = case["event"]["draws"][0][i]
                self.assertEqual(project_unbounded(raw, source["width"]), before)
                if edit["accepts"]:
                    self.assertEqual(project_unbounded(raw, edit["patch"]["width"]), edit["projection"])

    def test_rejects_stale_projection(self):
        report = Path(__file__).parent / "reports/replay-width.json"
        case = next(c for c in json.loads(report.read_text())["cases"]
                    if len(c["program"]["parts"]) == 2 and c["seed"] == 1)
        original = dict(event=case["event"], blob=case["blob"])
        nodes = case["event"]["choice_nodes"].copy()
        nodes[0] = dict(nodes[0], constraints=case["variants"][0]["constraints"])
        stale = dict(original, event=dict(case["event"], choice_nodes=nodes))
        with patch("replay_constraints.request", side_effect=[original, stale]):
            with self.assertRaisesRegex(ValueError, "changed choices"):
                verify(None, case)
