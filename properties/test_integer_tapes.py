import base64
import json
from pathlib import Path
import unittest

from mixed_campaign import payload


class IntegerTapes(unittest.TestCase):
    def test_signed_bytes_and_constraints(self):
        def integer(x):
            if isinstance(x, list):
                self.assertEqual(x[0], "integer")
                return int(x[1])
            self.assertIs(type(x), int)
            return x

        data = json.loads((Path(__file__).parent / "reports/mixed-integer-tapes.json").read_text())
        envelopes, flags, widths = set(), set(), set()
        for case in data["cases"]:
            envelopes.add(base64.b64decode(case["blob"])[0])
            event = case["event"]
            parts = case["program"]["parts"]
            self.assertEqual(len(parts), 5)
            self.assertEqual([node["value"] for node in event["choice_nodes"]], event["draws"][0])
            raw = bytearray(len(parts).to_bytes(4, "little"))
            positions = []
            for i, (p, node) in enumerate(zip(parts, event["choice_nodes"], strict=True)):
                self.assertEqual(node["type"], p["kind"])
                self.assertFalse(node["was_forced"])
                if p["kind"] == "boolean":
                    positions.append(i)
                    self.assertIs(type(node["value"]), bool)
                    raw.extend([1, node["value"]])
                    continue
                n = integer(node["value"])
                self.assertLessEqual(integer(p["lo"]), n)
                self.assertLessEqual(n, integer(p["hi"]))
                width = (n if n >= 0 else ~n).bit_length() // 8 + 1
                widths.add(width)
                raw.extend([0, 10])
                raw.extend(width.to_bytes(4, "little"))
                raw.extend(n.to_bytes(width, "little", signed=True))
            self.assertIn(positions, ([0], [4]))
            flags.update(positions)
            self.assertEqual(raw, payload(case["blob"]))
        self.assertEqual(flags, {0, 4})
        self.assertEqual(envelopes, {0, 1})
        self.assertTrue({1, 2, 8, 9} <= widths)
