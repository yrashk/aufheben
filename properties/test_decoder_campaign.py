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
