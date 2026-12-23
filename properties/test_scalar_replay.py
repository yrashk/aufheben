import unittest

from mixed_campaign import payload
from scalar_replay import probes, programs, signed_boundaries


class ScalarReplay(unittest.TestCase):
    def test_clone_boundaries_and_legacy_widths(self):
        p = dict(kind="integer", lo=0, hi=0, fail_at=0)
        checks = {name: (req, expected) for name, req, expected in probes(p, 0)}
        self.assertEqual(checks["empty-clone/raw"][0]["blob"], "AAIAAAAACgEAAAAABQAAAAA=")
        self.assertEqual(checks["short-non-ascii/raw"][0]["blob"], "AAEAAAAACgIAAAD8")
        for form in ("raw", "zlib"):
            for name in ("depth-101", "requested-clone", "truncated-clone",
                         "short-non-ascii", "empty", "boolean", "above", "below",
                         "short-bytes", "short-text", "short-float", "positive-overflow", "negative-overflow"):
                self.assertIsNone(checks[f"{name}/{form}"][1])
            for name in ("depth-100", "unused-clone", "empty-clone", "empty-magnitude",
                         "sign-extension", "unused-bytes", "unused-float", "unused-scalar",
                         "surrogate", "past-unicode", *(f"legacy-{i}" for i in range(10))):
                req, expected = checks[f"{name}/{form}"]
                result = expected["result"]
                self.assertEqual(result["draws"], [0])
                self.assertNotEqual(payload(req["blob"]), payload(result["blob"]))
                self.assertEqual(result["blob"], "AAEAAAAACgEAAAAA")

    def test_mapped_output_does_not_replace_recorded_input(self):
        p = dict(kind="affine", lo=-129, hi=-129, scale=-2, offset=3, fail_at=261)
        checks = {name: (req, expected) for name, req, expected in probes(p, 1)}
        self.assertNotIn("legacy-0/raw", checks)
        self.assertNotIn("legacy-9/raw", checks)
        req, expected = checks["legacy-1/raw"]
        self.assertEqual(payload(req["blob"])[-2:], bytes([127, 255]))
        self.assertEqual(expected["result"]["draws"], [261])
        self.assertEqual(expected["trace"][-1]["choice_nodes"][0]["value"], -129)

    def test_wide_choices_keep_sign_after_replay(self):
        for (p, seed), value in zip(signed_boundaries(), (2**127, -2**127-1), strict=True):
            checks = {name: result for name, _, result in probes(p, seed)}
            for form in ("raw", "zlib"):
                for name in ("original", "sign-extension", "unused"):
                    result = checks[f"{name}/{form}"]["result"]
                    self.assertEqual(result["draws"], [["integer", str(value)]])
                    self.assertEqual(payload(result["blob"])[10:], value.to_bytes(17, "little", signed=True))
                for name in ("above", "below", "truncated"):
                    self.assertIsNone(checks[f"{name}/{form}"])

    def test_fresh_inputs_repeat(self):
        cases = programs(738991, 16)
        self.assertEqual(cases, programs(738991, 16))
        self.assertEqual(len(cases), 17)
        self.assertEqual({p["kind"] for p, _ in cases}, {"integer", "affine"})
