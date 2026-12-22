import base64
from collections import Counter
import json
from pathlib import Path
import unittest
from unittest.mock import patch

import decoder_campaign as decoder


class DecoderCampaign(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.report = json.loads((Path(__file__).parent / "reports/v1-decoder.json").read_text())

    def test_reference_decoder(self):
        self.assertEqual(self.report, decoder.produce(self.report["seed"], 32))
        cases = self.report["cases"]
        for kind in ("boolean-raw", "boolean-compressed"):
            values = [case["value"] for case in cases if case["kind"] == kind]
            self.assertEqual(values, [False] + [True]*255)
        errors = Counter(c["kind"] for c in cases if c["value"] is None)
        self.assertEqual(errors, {"invalid-choice": 6, "truncated": 1, "checksum": 1})
        self.assertEqual(len(cases), 648)

    def test_original_integer_formats(self):
        import reference as ref
        from mixed_campaign import reference
        case = dict(seed=0, program=dict(kind="tuple", parts=[dict(kind="integer", lo=-300, hi=300)]))
        for blob, expected in [("AAEAAAAAAP8=", -1), ("AAEAAAAABf8=", 255),
                               ("AAEAAAAACgIAAAABAA==", 1), ("AAEAAAAACgAAAAA=", 0)]:
            event, _ = reference(case, blob)
            self.assertEqual(event["draws"], [[expected]])
        with self.assertRaises(ref.h.InvalidArgument):
            reference(case, "AAEAAAAACwA=")

    def test_noncanonical_echo(self):
        case = dict(blob="AAEAAAABAg==", value=True)
        node = dict(type="boolean", value=True, constraints=dict(p=0.5), was_forced=False)
        event = dict(phase="final", verdict="fail", draws=[[True]], choice_nodes=[node])
        with patch("decoder_campaign.request", return_value=dict(event=event, blob=case["blob"])):
            self.assertEqual(decoder.check(None, case), "noncanonical output")
        valid = base64.b64encode(bytes(1)+decoder.record(1)).decode()
        with patch("decoder_campaign.request", return_value=dict(event=event, blob=valid)):
            self.assertIsNone(decoder.check(None, case))
            self.assertEqual(decoder.check(None, dict(blob="AAIAAAABAf8B", value=None)),
                             "accepted invalid data")

    def test_integer_reference(self):
        import integer_decoder as ints
        from mixed_campaign import reference, payload
        report = json.loads((Path(__file__).parent / "reports/integer-decoder.json").read_text())
        self.assertEqual(report, ints.produce(report["seed"], 64))
        cases = report["cases"]
        self.assertEqual(len(cases), 426)
        self.assertEqual(sum(c["value"] is None for c in cases), 30)
        # Verify the independent minimal writer against actual generated failures.
        for x in (0, -1, 127, 128, -128, -129, -(2**127), 2**128-1, 2**256):
            p = ints.program(x)
            p["parts"][0].update(lo=x, hi=x)
            event, blob = reference(dict(seed=1, program=p))
            flag = event["draws"][0][1]
            self.assertEqual(payload(blob), ints.little(2)+ints.signed(x)+bytes([1, flag]))

    def test_integer_controls(self):
        import integer_decoder as ints
        raw = ints.little(2)+bytes([0, 0, 255, 1, 1])
        case = dict(blob=base64.b64encode(b"\0"+raw).decode(), value=-1)
        nodes = [dict(type="integer", value=-1, was_forced=False,
                      constraints=dict(min_value=-1, max_value=1, weights=None, shrink_towards=0)),
                 dict(type="boolean", value=True, constraints=dict(p=0.5), was_forced=False)]
        event = dict(phase="final", verdict="fail", draws=[[-1, True]], choice_nodes=nodes)
        with patch("integer_decoder.request", return_value=dict(event=event, blob=case["blob"])):
            self.assertEqual(ints.check(None, case), "noncanonical output")
            self.assertEqual(ints.check(None, dict(case, value=None)), "accepted invalid data")
            event["draws"][0][0] = 255
            self.assertNotEqual(ints.check(None, case), "noncanonical output")
            self.assertTrue(ints.check(None, case))
