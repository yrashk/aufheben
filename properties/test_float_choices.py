import math
import struct
import unittest

from address_replay import probe
from mixed_campaign import payload
from oracle import record, validate_float


class FloatChoiceTests(unittest.TestCase):
    def test_raw_choice_may_overflow_the_public_width(self):
        p = dict(kind="float", width=32)
        item = probe(dict(program=p, seed=9))
        self.assertEqual(item["event"]["draws"], [["f64", "47ed891d20000000"]])
        self.assertEqual(item["blob"], "AAEAAAACNQXqTEdiT84=")
        self.assertEqual(payload(item["short"]), bytes(4))

    def test_rounding_cannot_conceal_a_changed_tape(self):
        p = dict(kind="float", width=32)
        event, = record(p, 2, 1)["trace"]
        node, = event["choice_nodes"]
        raw = node["value"]
        tape = struct.pack("<IBd", 1, 2, raw)
        validate_float(p, event, tape)
        node["value"] = math.nextafter(raw, math.inf)
        validate_float(p, event)
        with self.assertRaisesRegex(ValueError, "choice bits"):
            validate_float(p, event, tape)

    def test_signed_zero_and_subnormal_limits(self):
        p = dict(kind="float", width=32, lo=-0., hi=-0.)
        event, = record(p, 0, 1)["trace"]
        event["draws"] = [["f64", "0000000000000000"]]
        with self.assertRaisesRegex(ValueError, "projection"):
            validate_float(p, event)
        node, = event["choice_nodes"]
        node["value"] = 0.
        with self.assertRaisesRegex(ValueError, "outside domain"):
            validate_float(p, event)
        node["constraints"]["smallest_nonzero_magnitude"] = 2.**-126
        with self.assertRaisesRegex(ValueError, "invalid float choice"):
            validate_float(p, event)

    def test_nan_payload_is_significant(self):
        p = dict(kind="float", width=64)
        event, = record(p, 1, 1)["trace"]
        event["choice_nodes"][0]["value"] = ["float", 0xfff8000000000001]
        event["draws"] = [["f64", "fff8000000000001"]]
        validate_float(p, event)
        event["draws"][0][1] = "fff8000000000000"
        with self.assertRaisesRegex(ValueError, "projection"):
            validate_float(p, event)

    def test_generated_nan_payloads(self):
        import json
        from pathlib import Path
        from float_nan import generate
        report = generate()
        saved = Path(__file__).parent/'reports'/'float-nan-payloads.json'
        self.assertEqual(report, json.loads(saved.read_text()))
        self.assertEqual(len(report['examples']), 78)
        first = report['examples'][0]
        self.assertEqual(first['case']['seed'], 84)
        self.assertEqual(first['bits'], '7ffdb2498bc19a4f')
